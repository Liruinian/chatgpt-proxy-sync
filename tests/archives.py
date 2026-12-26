"""Check the exact files that will be distributed, even outside a Git checkout."""
import hashlib
from pathlib import Path, PurePosixPath
import re
import sys
from zipfile import ZipFile


def require(ok, message):
    if not ok:
        raise ValueError(message)


def check(path, platform):
    with ZipFile(path) as archive:
        require(archive.testzip() is None, f"Bad CRC: {path}")
        roots = {PurePosixPath(n).parts[0] for n in archive.namelist()}
        require(len(roots) == 1, "Expected a single versioned folder")
        root = roots.pop()
        require(re.fullmatch(rf"{re.escape(path.stem)}-v\d+\.\d+\.\d+", root), root)
        files = {item.filename[len(root)+1:]: item for item in archive.infolist()}
        require(len(files) == len(archive.infolist()), "Duplicate file names")
        windows = platform == "Windows"
        expected = {"README.txt", "LICENSE"}
        for action in ("Install", "Status", "Uninstall"):
            entry = action + ("-Windows.cmd" if windows else ".command")
            expected.add(entry)
            body = archive.read(files[entry]).decode("ascii")
            if windows:
                require(f'%~dp0src\\ProxySync.ps1" -Action {action}' in body, entry)
                require("RemoteSigned" in body, entry)
            else:
                require(f"./src/proxy-sync.sh {action.lower()}" in body, entry)
                require(files[entry].external_attr >> 16 & 0o111 == 0o111, entry)
        if windows:
            expected.update("src/" + f + ".ps1" for f in
                            ("ProxySync", "ProxySettings", "ProxyEnvironment", "ConnectionLog"))
        else:
            expected.add("src/proxy-sync.sh")
            expected.update("src/lib/" + f for f in
                            ("environment.sh", "proxy.awk", "connection.awk", "watch-proxy.c"))
        require(set(files) == expected, f"Unexpected or missing files: {set(files) ^ expected}")
        require(b"MIT License" in archive.read(files["LICENSE"]), "MIT license missing")
        for name, entry in files.items():
            data = archive.read(entry)
            require(entry.external_attr >> 16 & 0o170000 == 0o100000, name)
            if windows:
                require(b"\n" not in data.replace(b"\r\n", b""), f"Expected CRLF: {name}")
                if name.endswith((".ps1", ".txt")):
                    require(data.startswith(b"\xef\xbb\xbf"), f"Missing BOM: {name}")
            else:
                require(b"\r" not in data, f"Expected LF: {name}")
            data.decode("utf-8-sig")
        print(f"{platform}: {len(files)} files, paths, permissions and encodings OK")
        return root[len(path.stem)+1:]


def main(directory):
    checksums = {}
    for platform in ("Windows", "macOS"):
        path = directory / f"ChatGPT-Proxy-Sync-{platform}.zip"
        version = check(path, platform)
        if platform == "Windows":
            first_version = version
        else:
            require(first_version == version, "Mismatched releases")
        checksums[path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
    lines = (directory / "SHA256SUMS.txt").read_text(encoding="ascii").splitlines()
    require(sorted(lines) == sorted(f"{sha}  {name}" for name, sha in checksums.items()),
            "SHA256SUMS.txt differs from distribution files")
    print(f"{version}: both SHA-256 hashes match")


if __name__ == "__main__":
    main(Path(sys.argv[1]) if len(sys.argv) == 2 else Path("dist"))
