"""Require a matching native host and archive before running offline install checks."""
import argparse
import hashlib
import json
from pathlib import Path
import platform
import struct
import subprocess
import sys
import tarfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
TARGETS = ("linux-x86_64", "linux-aarch64", "macos-arm64", "macos-x86_64", "windows-x86_64")


def require_host(target):
    system, arch = target.split("-")
    actual = platform.machine().lower().replace("amd64", "x86_64")
    if sys.platform != {"linux": "linux", "macos": "darwin", "windows": "win32"}[system] or actual != arch:
        raise SystemExit(f"{target} requires a native runner, got {sys.platform} {actual}")
    if system == "macos":
        translated = subprocess.check_output(["sysctl", "-in", "sysctl.proc_translated"], text=True)
        if translated.strip() == "1":
            raise SystemExit("Rosetta translation detected")
    if system == "windows":
        import ctypes
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        process, host = ctypes.c_ushort(), ctypes.c_ushort()
        if not kernel.IsWow64Process2(-1, ctypes.byref(process), ctypes.byref(host)) or host.value != 0x8664 or process.value:
            raise SystemExit("Native x64 Windows required")


def check_header(target, header):
    if target.startswith("linux-"):
        machine = 183 if target.endswith("aarch64") else 62
        ok = header[:6] == b"\x7fELF\x02\x01" and header[18:20] == struct.pack("<H", machine)
    elif target.startswith("windows-"):
        offset = int.from_bytes(header[60:64], "little")
        ok = header[:2] == b"MZ" and header[offset:offset + 6] == b"PE\0\0\x64\x86"
    else:
        cpu = 0x0100000C if target.endswith("arm64") else 0x01000007
        ok = header[:8] == struct.pack("<II", 0xfeedfacf, cpu)
    if not ok:
        raise SystemExit(f"Unexpected compiler format or CPU for {target}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=TARGETS)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--previous", action="append", type=Path, default=[])
    parser.add_argument("--report", type=Path, required=True)
    args = parser.parse_args()
    require_host(args.target)
    archive = args.archive.resolve()
    digest = hashlib.sha256()
    with archive.open("rb") as src:
        for block in iter(lambda: src.read(1024 * 1024), b""):
            digest.update(block)
    checksum = digest.hexdigest()
    if Path(str(archive) + ".sha256").read_bytes() != f"{checksum}  {archive.name}\n".encode():
        raise SystemExit("Archive checksum or filename mismatch")
    if args.target == "windows-x86_64":
        with zipfile.ZipFile(archive) as package, package.open("bin/eskiuc.exe") as binary:
            check_header(args.target, binary.read(4096))
        cmd = ["pwsh", "-NoProfile", "-File", ROOT / "tests/selfhost/windows_upgrade.ps1", "-Archive", archive]
        if len(args.previous) > 1:
            parser.error("Supply one previous Windows ZIP")
        if args.previous:
            cmd.extend(["-Previous", args.previous[0].resolve()])
    else:
        with tarfile.open(archive) as package, package.extractfile("bin/eskiuc") as binary:
            check_header(args.target, binary.read(4096))
        cmd = ["bash", ROOT / "tests/selfhost/upgrade.sh", archive, *args.previous]
    subprocess.run(cmd, check=True)
    result = {"target": args.target, "os_release": platform.release(), "archive": archive.name,
              "sha256": checksum, "install": "passed", "reinstall": "passed",
              "interrupted_update": "passed", "interrupted_rollback": "passed",
              "obsolete_file_cleanup": "passed", "local_edit_protection": "passed",
              "upgrades_passed": [path.name for path in args.previous]}
    args.report.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
