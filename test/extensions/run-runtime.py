#!/usr/bin/env python3
"""Exercise the production runtime with original local assets and hidden views."""
import os
import http.server
import json
import pathlib
import plistlib
import shutil
import subprocess
import tempfile
import threading
import sys
import uuid
ROOT = pathlib.Path(__file__).resolve().parents[2]
store_mode = '--store' in sys.argv or '--arena' in sys.argv or '--fireflies' in sys.argv
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = b'<!doctype html><html><head><title>Fixture</title></head><body>Original local fixture</body></html>'
        self.send_response(200)
        self.send_header('Content-Type', 'text/html')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *args):
        pass
with tempfile.TemporaryDirectory(prefix='broder-runtime-') as directory:
    root = pathlib.Path(directory)
    fixture = root / 'fixture'
    shutil.copytree(ROOT / 'test/extensions/fixture', fixture)
    manifest = json.loads((fixture / 'manifest.json').read_text())
    manifest['options_ui'] = {'page': 'popup.html', 'open_in_tab': True}
    manifest['permissions'].append('contextMenus')
    manifest['permissions'].append('cookies')
    manifest['host_permissions'].append('https://cookies.example.test/*')
    manifest['permissions'].append('sidePanel')
    manifest['side_panel'] = {'default_path': 'popup.html'}
    manifest['web_accessible_resources'] = [{'resources': ['popup.html', 'popup.js'], 'matches': ['http://127.0.0.1/*']}]
    manifest['permissions'] += ['identity', 'offscreen', 'idle', 'system.display', 'notifications', 'tabCapture']
    (fixture / 'manifest.json').write_text(json.dumps(manifest))
    background = (fixture / 'background.js').read_text().replace(
        'browser.runtime.onMessage.addListener(async (message) => {',
        'browser.runtime.onMessage.addListener(async (message) => {\n  if (typeof message === "string" && message.startsWith("regression-")) return (await compatRegressionMessage(message)) ?? runtimeRegressionMessage(message);')
    (fixture / 'background.js').write_text(background + '\n' + '\n'.join((ROOT / 'test/extensions/fixture' / name).read_text() for name in ['runtime-regressions.js', 'cookie-regressions.js', 'compat-regressions.js']))
    with (fixture / 'popup.js').open('a') as popup:
        popup.write('\n' + (ROOT / 'test/extensions/fixture/runtime-popup-regressions.js').read_text())
    binary = root / 'runtime'
    # WebKit offers navigator.mediaDevices only to an app that says why it wants
    # the camera or microphone, as Broder's own Info.plist does. Without a bundle
    # identifier, WebKit goes on keeping this binary's data under its file name.
    usage = root / 'Info.plist'
    usage.write_bytes(plistlib.dumps({'NSCameraUsageDescription': 'Runtime tests.', 'NSMicrophoneUsageDescription': 'Runtime tests.', 'NSAudioCaptureUsageDescription': 'Runtime tests.'}))
    subprocess.run(['xcrun','clang','-fobjc-arc','-fblocks','-framework','AppKit','-framework','WebKit','-framework','Security','-framework','ImageIO','-framework','UniformTypeIdentifiers','-framework','CoreAudio','-lz',f'-Wl,-sectcreate,__TEXT,__info_plist,{usage}',str(ROOT/('test/extensions/runtime-store.m' if store_mode else 'test/extensions/runtime.m')),str(ROOT/'src/extension_package.m'),str(ROOT/'src/extension_patterns.m'),str(ROOT/'src/extension_diagnostics.m'),'-o',str(binary)],check=True)
    server = http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler)
    threading.Thread(target=server.serve_forever,daemon=True).start()
    try:
        args = [str(binary), str(root/'profile')]
        if not store_mode:
            args.append(str(fixture))
        args.append(f'http://127.0.0.1:{server.server_port}/')
        if '--arena' in sys.argv:
            args.append('arena')
        if '--fireflies' in sys.argv:
            args.append('fireflies')
        environment = os.environ.copy()
        environment.pop('BRODER_TEST_STORAGE_QUOTA', None)
        environment.pop('BRODER_TEST_COOKIE_EVENTS', None)
        environment.pop('BRODER_TEST_TAP', None)
        # Listens to this test's own WebKit for a minute while its tab plays a
        # quiet tone that can be heard. macOS may ask whether the app that
        # started the test may record system audio.
        if '--tap' in sys.argv:
            environment['BRODER_TEST_TAP'] = '1'
        if '--storage-quota' in sys.argv:
            environment['BRODER_TEST_STORAGE_QUOTA'] = '1'
        if '--cookie-events' in sys.argv:
            environment['BRODER_TEST_COOKIE_EVENTS'] = '1'
        result = subprocess.run(args, timeout=360 if '--tap' in sys.argv else 180, env=environment)
    finally:
        server.shutdown()
        # WebKit keeps controller metadata/DNR caches outside WebsiteDataStore.
        # Remove only the two fresh UUIDs recorded by this isolated test process.
        cleanup = root / 'profile/lifecycle-cleanup.json'
        if cleanup.exists():
            owned = json.loads(cleanup.read_text())
            webkit = pathlib.Path.home() / 'Library/WebKit/runtime'
            for kind, key, upper in [('WebExtensions', 'controller', True), ('WebsiteDataStore', 'website', False)]:
                value = str(uuid.UUID(owned[key]))
                target = webkit / kind / (value.upper() if upper else value)
                if target.exists():
                    shutil.rmtree(target)
    raise SystemExit(result.returncode)
