#!/usr/bin/env python3
"""Compile and run the original, hidden WebKit extension prototype in isolation."""
import pathlib
import sys
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory(prefix="broder-extension-prototype-") as directory:
    binary = pathlib.Path(directory) / "extension-prototype"
    subprocess.run([
        "xcrun", "clang", "-fobjc-arc", "-fblocks", "-mmacosx-version-min=27.0",
        "-framework", "Foundation", "-framework", "AppKit", "-framework", "WebKit",
        str(ROOT / "src/extensions_native.m"), str(ROOT / "test/extensions/main.m"),
        "-o", str(binary)
    ], check=True)
    result = subprocess.run([str(binary), str(ROOT / "test/extensions/fixture"), *sys.argv[1:]], timeout=90)
    raise SystemExit(result.returncode)
