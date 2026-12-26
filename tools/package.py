#!/usr/bin/env python3
"""Build both user downloads from an immutable Git tree, without a checkout filter."""
import argparse
import hashlib
from pathlib import Path
import re
import stat
import subprocess
import time
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
PRODUCT = "ChatGPT-Proxy-Sync"
ACTIONS = ("Install", "Status", "Uninstall")
# Explicit lists prevent untracked files, diagnostics and compiler output leaking.
FILES = {
    "macOS": (
        *(f"{action}.command" for action in ACTIONS),
        "src/proxy-sync.sh", "src/lib/environment.sh", "src/lib/proxy.awk",
        "src/lib/connection.awk", "src/lib/watch-proxy.c",
    ),
    "Windows": (
        *(f"{action}-Windows.cmd" for action in ACTIONS),
        "src/ProxySync.ps1", "src/ProxySettings.ps1",
        "src/ProxyEnvironment.ps1", "src/ConnectionLog.ps1",
    ),
}


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def payload(commit, platform, name):
    path = name if name == "LICENSE" else f"{platform.lower()}/{name}"
    data = git("show", f"{commit}:{path}")
    if not data.strip():
        raise ValueError(f"Empty file: {path}")
    text = data.decode("utf-8-sig").replace("\r\n", "\n")
    if platform == "Windows":
        text = text.replace("\n", "\r\n")
        # Windows PowerShell 5.1 needs a BOM for non-ASCII text. cmd.exe
        # instead expects an ASCII batch file without a BOM.
        if name.endswith(".cmd"):
            return text.encode("ascii")
        if name.endswith((".ps1", ".txt")):
            return text.encode("utf-8-sig")
    return text.encode("utf-8")


def build(commit, version, platform, directory, timestamp):
    folder = f"{PRODUCT}-{platform}-{version}"
    path = directory / f"{PRODUCT}-{platform}.zip"
    contents = {}
    for name in (*FILES[platform], "README.txt", "LICENSE"):
        data = payload(commit, platform, name)
        contents[f"{folder}/{name}"] = data

    with ZipFile(path, "w") as archive:
        for name, data in contents.items():
            info = ZipInfo(name, timestamp)
            info.create_system = 3
            mode = 0o755 if name.endswith((".command", ".sh")) else 0o644
            info.external_attr = (stat.S_IFREG | mode) << 16
            info.compress_type = ZIP_DEFLATED
            archive.writestr(info, data)
    with ZipFile(path) as archive:
        if archive.namelist() != list(contents) or archive.testzip():
            raise ValueError(f"Invalid archive: {path}")
        for name, data in contents.items():
            if archive.read(name) != data:
                raise ValueError(f"Invalid archive entry: {name}")
    return path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", help="Release tag, e.g. v1.0.0")
    parser.add_argument("--ref", default="HEAD", help="Local commit or tag (default: HEAD)")
    parser.add_argument("--output", type=Path, default=ROOT / "dist")
    args = parser.parse_args()
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", args.version):
        parser.error("Use a version like v1.0.0")
    commit = git("rev-parse", "--verify", "--end-of-options", args.ref + "^{commit}").decode().strip()
    timestamp = time.gmtime(int(git("show", "-s", "--format=%ct", commit)))[:6]
    args.output.mkdir(parents=True, exist_ok=True)
    print(f"Packaging {commit} as {args.version}")
    checksums = []
    for platform in FILES:
        path = build(commit, args.version, platform, args.output, timestamp)
        checksums.append(f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.name}\n")
    manifest = "".join(checksums)
    (args.output / "SHA256SUMS.txt").write_bytes(manifest.encode("ascii"))
    print(manifest, end="")


if __name__ == "__main__":
    main()
