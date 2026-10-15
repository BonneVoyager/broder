#!/usr/bin/env python3
"""Build Broder's local, LLVM-free ARM64 Zig compiler and regression programs."""
import argparse
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
import tarfile
import urllib.request

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
WORK = ROOT / ".build/zig-toolchain"
SOURCE = WORK / "zig-0.17.0"
PREFIX = WORK / "diagnostic"
COMPILER = PREFIX / "bin/zig"
ARCHIVE_SHA = "b6c7f1728f043700d6529bac980800792f824256a9d2f1839b3d62beed0b8abd"


def run(args, **kwargs):
    subprocess.run([str(arg) for arg in args], check=True, **kwargs)


def bootstrap():
    WORK.mkdir(parents=True, exist_ok=True)
    archive = WORK / "zig-0.17.0.tar.xz"
    if not archive.exists():
        urllib.request.urlretrieve("https://ziglang.org/download/0.17.0/zig-0.17.0.tar.xz", archive)
    hasher = hashlib.sha256()
    with archive.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            hasher.update(chunk)
    digest = hasher.hexdigest()
    if digest != ARCHIVE_SHA:
        raise RuntimeError("Zig source archive checksum mismatch")
    if not SOURCE.exists():
        with tarfile.open(archive) as source_archive:
            source_archive.extractall(WORK)  # Verified, pinned official source archive.
    for patch in sorted((HERE / "patches").glob("*.patch")):
        reverse = subprocess.run(
            ["patch", "--dry-run", "--batch", "-R", "-p1", "-i", str(patch)],
            cwd=SOURCE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        if reverse.returncode == 0:
            continue
        run(["patch", "--dry-run", "--batch", "--forward", "-p1", "-i", patch], cwd=SOURCE)
        run(["patch", "--batch", "--forward", "-p1", "-i", patch], cwd=SOURCE)
    env = dict(os.environ, ZIG_LIB_DIR=str(SOURCE / "lib"))
    # LLVM bootstraps the compiler executable. The resulting compiler has no
    # LLVM dependency; all target programs below explicitly use -fno-llvm.
    run([
        os.environ.get("BOOTSTRAP_ZIG", "zig"), "build", "-j1", "-Doptimize=debug",
        "-Dstrip=false", "-Denable-llvm=false", "-Duse-llvm=true", "-Dno-lib=true",
        "-Dno-langref=true", "-Dversion-string=0.17.0-broder", "-Ddev=broder",
        "-Ddebug-extensions=true", "--prefix", PREFIX, "--summary", "all",
    ], cwd=SOURCE, env=env)
    lib = PREFIX / "lib"
    if not lib.exists():
        lib.symlink_to(SOURCE / "lib", target_is_directory=True)


def regressions():
    output = WORK / "tests"
    output.mkdir(exist_ok=True)
    bridge = output / "abi.o"
    run(["xcrun", "clang", "-c", "-O2", HERE / "tests/abi.c", "-o", bridge])
    for source in sorted((HERE / "tests").glob("*.zig")):
        executable = output / source.stem
        run([COMPILER, "build-exe", source, "-j1", "-fno-llvm", "-fno-lld",
             "-fno-compiler-rt", "-lc", "-Ofast", "-fstrip", bridge, f"-femit-bin={executable}"])
        run([executable])


def app():
    """Keep Clang for the existing Objective-C/C bridges; Zig emits Zig code."""
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    output = WORK / "app"
    output.mkdir(exist_ok=True)
    build = (ROOT / "build.zig").read_text()
    args = [COMPILER, "build-exe", "-j1", "-mcpu=baseline-aes-sha2", "-fno-llvm", "-fno-lld", "-fno-compiler-rt"]
    # Read the existing module's bridge and framework lists to avoid drifting
    # away from the standard application build.
    for source in re.findall(r'm.addCSourceFile\(.+?b.path\("([^"]+)"\)', build):
        obj = output / (Path(source).name + ".o")
        flags = ["-fobjc-arc", "-fblocks"] if source.endswith(".m") else []
        run(["xcrun", "clang", "-c", "-O2", "-isysroot", sdk, *flags, source, "-o", obj])
        args.append(obj)
    args += ["-fstrip", "-Ofast", "-isystem", sdk + "/usr/include",
             "-F", sdk + "/System/Library/Frameworks", "-L", sdk + "/usr/lib",
             "-Mroot=src/main.zig", "-lc", "-lz", "-lobjc", "-lsqlite3"]
    for framework in re.findall(r'm.linkFramework\("([^"]+)"', build):
        args += ["-needed_framework" if framework == "UniformTypeIdentifiers" else "-framework", framework]
    run([*args, "--name", "broder", f"-femit-bin={output / 'broder'}"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["bootstrap", "test", "app"])
    args = parser.parse_args()
    os.chdir(ROOT)
    if args.command != "bootstrap" and not COMPILER.exists():
        parser.error("run bootstrap first")
    {"bootstrap": bootstrap, "test": regressions, "app": app}[args.command]()


if __name__ == "__main__":
    # One process group, one compiler at a time, 48 GiB total footprint ceiling.
    # The guard holds a workspace lock for the entire command, including Clang.
    if len(sys.argv) > 1 and sys.argv[1] == "--guarded":
        del sys.argv[1]
        try:
            main()
        except subprocess.CalledProcessError as error:
            sys.exit(error.returncode if error.returncode > 0 else 128 - error.returncode)
    else:
        sys.exit(subprocess.call([sys.executable, str(HERE / "guard.py"),
                                 sys.executable, __file__, "--guarded", *sys.argv[1:]]))
