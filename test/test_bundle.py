#!/usr/bin/env python3
"""Exercise the build's Zig packager without installing the user's app."""
import hashlib
import os
import plistlib
import shutil
from pathlib import Path
import subprocess
import tempfile
import unittest
import sys


ROOT = Path(__file__).resolve().parents[1]
PACKAGER = Path(sys.argv.pop(1)).resolve()
INTERNAL_ASSETS = (
    'settings/index.html', 'settings/page.js', 'history/index.html',
    'history/page.js', 'extensions/index.html', 'extensions/page.js',
    'bookmarks/index.html', 'bookmarks/page.js', 'shared/client.js', 'shared/style.css',
)


def bundle_hashes(directory):
    return {str(path.relative_to(directory)): hashlib.sha256(path.read_bytes()).hexdigest()
        for path in sorted(directory.rglob('*')) if path.is_file()}


class BundleTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="broder-bundle-test-")
        self.addCleanup(self.temporary.cleanup)
        self.directory = Path(self.temporary.name)
        self.bin_directory = self.directory / "bin"
        self.bin_directory.mkdir()
        self.tools_directory = self.directory / "tools"
        self.tools_directory.mkdir()
        self.bundle = self.directory / "Applications" / "Broder.app"
        self.executable = self.bundle / "Contents" / "MacOS" / "Broder"
        self.environment = dict(os.environ,
            PATH=str(self.tools_directory) + os.pathsep + os.environ["PATH"])
        self.environment.pop("PROVISIONING_PROFILE", None)
        self.environment.pop("BRODER_TEST_CODESIGN_FAILURE", None)
        self.tool("codesign", """#!/bin/sh
if [ "${BRODER_TEST_CODESIGN_FAILURE:-}" = 1 ] && [ "$1" = --verify ]; then
  exit 65
fi
exec /usr/bin/codesign "$@"
""")

    def tool(self, name, contents):
        filename = self.tools_directory / name
        filename.write_text(contents)
        filename.chmod(0o755)

    def compile(self, version):
        source = self.directory / "fixture.c"
        source.write_text("""#include <stdio.h>
int main(void) {
    printf("ready-%d\\n", VERSION); fflush(stdout);
    while (getchar() != EOF) { printf("running-%d\\n", VERSION); fflush(stdout); }
    return 0;
}
""")
        subprocess.run(["/usr/bin/clang", f"-DVERSION={version}", str(source),
            "-o", str(self.bin_directory / "broder")], check=True, capture_output=True)

    def install(self, *, fail_verification=False, asset_overrides=None):
        environment = dict(self.environment)
        if fail_verification:
            environment["BRODER_TEST_CODESIGN_FAILURE"] = "1"
        unsigned = self.directory / 'unsigned'
        signed = self.directory / 'signed.app'
        shutil.rmtree(unsigned, ignore_errors=True)
        shutil.rmtree(signed, ignore_errors=True)
        for source, relative in [
            (self.bin_directory / 'broder', 'Contents/MacOS/Broder'),
            (ROOT / 'resources/Info.plist', 'Contents/Info.plist'),
            (ROOT / 'resources/AppIcon.icns', 'Contents/Resources/AppIcon.icns'),
            (ROOT / 'src/unicode/LICENSE.txt', 'Contents/Resources/Unicode-LICENSE.txt'),
        ]:
            target = unsigned / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
        for asset in INTERNAL_ASSETS:
            target = unsigned / 'Contents/Resources/internal' / asset
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes((asset_overrides or {}).get(asset,
                (ROOT / 'resources/internal' / asset).read_bytes()))
        (unsigned / 'Contents/PkgInfo').write_bytes(b'APPL????')
        signed_result = subprocess.run([str(PACKAGER), 'sign', str(unsigned),
            str(ROOT / 'resources/Broder.entitlements'), '-', str(signed), str(self.tools_directory / 'codesign')], cwd=ROOT,
            env=environment, text=True, capture_output=True, timeout=60)
        if signed_result.returncode:
            return signed_result
        before = bundle_hashes(signed)
        result = subprocess.run([str(PACKAGER), 'publish', str(signed), str(self.bundle), str(self.tools_directory / 'codesign')],
            cwd=ROOT, env=environment, text=True, capture_output=True, timeout=60)
        self.assertEqual(bundle_hashes(signed), before,
            'Publishing must leave every cached signed file intact')
        return result

    def test_rebuild_preserves_the_running_signed_executable(self):
        self.compile(1)
        installed = self.install()
        self.assertEqual(installed.returncode, 0, installed.stdout + installed.stderr)
        original_inode = self.executable.stat().st_ino
        with self.executable.open("rb") as original:
            original_contents = original.read()
            process = subprocess.Popen([str(self.executable)], stdin=subprocess.PIPE,
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            try:
                self.assertEqual(process.stdout.readline(), "ready-1\n")
                self.compile(2)
                rebuilt = self.install()
                self.assertEqual(rebuilt.returncode, 0, rebuilt.stdout + rebuilt.stderr)
                self.assertNotEqual(self.executable.stat().st_ino, original_inode,
                    "Installing must replace the executable, not overwrite its live inode")
                original.seek(0)
                self.assertEqual(original.read(), original_contents,
                    "The executable mapped by the running process must remain unchanged")
                self.assertIsNone(process.poll(), "The running signed app must survive a rebuild")
                process.stdin.write("\n")
                process.stdin.flush()
                self.assertEqual(process.stdout.readline(), "running-1\n")
                new_process = subprocess.run([str(self.executable)], input="", text=True,
                    capture_output=True, timeout=10)
                self.assertEqual(new_process.returncode, 0, new_process.stderr)
                self.assertEqual(new_process.stdout, "ready-2\n")
            finally:
                process.stdin.close()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
                process.stdout.close()
                process.stderr.close()

    def test_verification_failure_preserves_the_installed_app(self):
        self.compile(1)
        installed = self.install()
        self.assertEqual(installed.returncode, 0, installed.stdout + installed.stderr)
        original_inode = self.executable.stat().st_ino
        original_contents = self.executable.read_bytes()
        self.compile(2)
        failed = self.install(fail_verification=True)
        self.assertNotEqual(failed.returncode, 0)
        self.assertEqual(self.executable.stat().st_ino, original_inode)
        self.assertEqual(self.executable.read_bytes(), original_contents,
            "A rejected build must never replace the installed app")

    def test_bundle_identity_resources_and_url_registration(self):
        self.compile(1)
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        with (self.bundle / 'Contents/Info.plist').open('rb') as source:
            info = plistlib.load(source)
        self.assertEqual(info['CFBundleIdentifier'], 'org.libred.broder')
        self.assertEqual(info['CFBundleName'], 'Broder')
        self.assertEqual(info['CFBundleExecutable'], 'Broder')
        self.assertEqual(info['LSMinimumSystemVersion'], '27.0')
        self.assertEqual(info['CFBundleURLTypes'][0]['CFBundleURLSchemes'], ['http', 'https'])
        self.assertEqual((self.bundle / 'Contents/Resources/AppIcon.icns').read_bytes(),
            (ROOT / 'resources/AppIcon.icns').read_bytes())
        self.assertTrue((self.bundle / 'Contents/Resources/Unicode-LICENSE.txt').is_file())
        assets = self.bundle / 'Contents/Resources/internal'
        self.assertEqual(set(bundle_hashes(assets)), set(INTERNAL_ASSETS))
        for asset in INTERNAL_ASSETS:
            self.assertEqual((assets / asset).read_bytes(),
                (ROOT / 'resources/internal' / asset).read_bytes())
        self.assertEqual(bundle_hashes(self.bundle), bundle_hashes(self.directory / 'signed.app'))
        self.assertEqual(list(self.bundle.rglob('*.png')), [])
        self.assertEqual(list(self.bundle.parent.glob('.broder-bundle-*')), [])


    def test_asset_only_update_is_signed_and_preserves_previous_cached_artifact(self):
        self.compile(1)
        first = self.install()
        self.assertEqual(first.returncode, 0, first.stdout + first.stderr)
        old_cache = self.directory / 'previous-cached.app'
        shutil.copytree(self.directory / 'signed.app', old_cache)
        original_hashes = bundle_hashes(old_cache)
        original_executable = (self.bin_directory / 'broder').read_bytes()
        asset = 'shared/style.css'
        updated = (ROOT / 'resources/internal' / asset).read_bytes() + b'\n/* asset-only fixture update */\n'
        second = self.install(asset_overrides={asset: updated})
        self.assertEqual(second.returncode, 0, second.stdout + second.stderr)
        self.assertEqual((self.bin_directory / 'broder').read_bytes(), original_executable,
            'The executable input is unchanged in this asset-only update')
        self.assertEqual((self.bundle / 'Contents/Resources/internal' / asset).read_bytes(), updated)
        seal = 'Contents/_CodeSignature/CodeResources'
        self.assertNotEqual(bundle_hashes(self.bundle)[seal], original_hashes[seal],
            'The signature must seal the new resource contents')
        self.assertEqual(bundle_hashes(old_cache), original_hashes,
            'Publishing updated assets must preserve the previous cached artifact')
        verified = subprocess.run(['/usr/bin/codesign', '--verify', '--strict', str(old_cache)],
            text=True, capture_output=True, timeout=30)
        self.assertEqual(verified.returncode, 0, verified.stdout + verified.stderr)

    def test_tampered_internal_asset_is_rejected_before_publication(self):
        self.compile(1)
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        installed_hashes = bundle_hashes(self.bundle)
        signed = self.directory / 'signed.app'
        asset = signed / 'Contents/Resources/internal/shared/client.js'
        asset.write_bytes(asset.read_bytes() + b'\n/* unsigned modification */\n')
        tampered_hashes = bundle_hashes(signed)
        result = subprocess.run([str(PACKAGER), 'publish', str(signed), str(self.bundle),
            '/usr/bin/codesign'], cwd=ROOT, env=self.environment,
            text=True, capture_output=True, timeout=60)
        self.assertNotEqual(result.returncode, 0,
            'Publishing must reject a changed internal asset even when the executable is intact')
        self.assertEqual(bundle_hashes(self.bundle), installed_hashes)
        self.assertEqual(bundle_hashes(signed), tampered_hashes)
        self.assertEqual(list(self.bundle.parent.glob('.broder-bundle-*')), [])


if __name__ == "__main__":
    unittest.main()
