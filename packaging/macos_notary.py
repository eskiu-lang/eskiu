"""Offline macOS preflight and unsigned installer assembly. Never submits to Apple."""
import argparse
from pathlib import Path
import re
import subprocess
import sys


def output(*args):
    return subprocess.run(args, check=True, text=True, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT).stdout


def check_signature(details, team):
    if not team:
        if "Signature=adhoc" not in details:
            raise ValueError("Rehearsal expects ad hoc signatures")
        return
    lines = details.splitlines()
    if f"TeamIdentifier={team}" not in lines or not any(
            line.startswith("Authority=Developer ID Application: ") and line.endswith(f"({team})")
            for line in lines):
        raise ValueError("Unexpected Developer ID Application identity")
    if not re.search(r"flags=0x[0-9a-fA-F]+\([^)]*\bruntime\b", details):
        raise ValueError("Missing hardened runtime")
    if not any(line.startswith("Timestamp=") and line[10:].strip() not in ("", "none") for line in lines):
        raise ValueError("Missing secure timestamp")


def validate(root, arch, team):
    root = root.resolve(strict=True)
    driver = root / "bin/eskiuc"
    deps = root / "lib/deps"
    if not driver.is_file() or not (root / "lib/eskiu/stdlib/result.esk").is_file():
        raise ValueError("Incomplete compiler tree")
    if not deps.is_dir() or not any(deps.glob("libLLVM*.dylib")):
        raise ValueError("Missing bundled LLVM")
    binaries = set()
    for path in root.rglob("*"):
        resolved = path.resolve(strict=True)
        if not resolved.is_relative_to(root):
            raise ValueError(f"Link escapes package: {path}")
        if path.is_dir():
            continue
        if not path.is_file():
            raise ValueError(f"Unexpected file type: {path}")
        if path == driver or path.parent == deps:
            binaries.add(resolved)
        elif path.is_relative_to(root / "lib/eskiu/stdlib") or path.is_relative_to(root / "share/licenses"):
            if path.stat().st_mode & 0o111:
                raise ValueError(f"Unexpected executable: {path}")
        else:
            raise ValueError(f"Unexpected package entry: {path}")
    for binary in sorted(binaries):
        output("lipo", binary, "-verify_arch", arch)
        output("codesign", "--verify", "--strict", binary)
        check_signature(output("codesign", "-dv", "--verbose=4", binary), team)
        # A dylib's own install name is listed before its dependencies.
        ids = output("otool", "-D", binary).splitlines()[1:] if binary.parent == deps else []
        for line in output("otool", "-L", binary).splitlines()[1:]:
            dep = line.strip().split(" (compatibility version", 1)[0]
            if dep in ids or dep.startswith(("/usr/lib/", "/System/Library/")):
                continue
            if dep.startswith("@executable_path/"):
                target = driver.parent / dep.removeprefix("@executable_path/")
            elif dep.startswith("@loader_path/"):
                target = binary.parent / dep.removeprefix("@loader_path/")
            else:
                raise ValueError(f"Unresolved dependency: {dep}")
            if target.resolve() not in binaries:
                raise ValueError(f"Unbundled dependency: {dep}")
    return len(binaries)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, help="Final staged compiler tree")
    parser.add_argument("--arch", choices=("arm64", "x86_64"), required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--output", type=Path, required=True)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--rehearsal", action="store_true")
    group.add_argument("--team", help="Expected Apple Developer Team ID")
    args = parser.parse_args()
    if sys.platform != "darwin":
        parser.error("macOS tools required")
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.version):
        parser.error("Expected a numeric release version")
    if not args.rehearsal and not re.fullmatch("[A-Z0-9]{10}", args.team):
        parser.error("Expected a ten-character Apple Team ID")
    dest = args.output.absolute()
    if dest.suffix != ".pkg" or dest.exists() or dest.is_symlink() or dest.resolve().is_relative_to(args.root.resolve()):
        parser.error("Choose a new .pkg outside the staged tree")
    count = validate(args.root, args.arch, args.team)
    identifier = "org.eskiu-lang.eskiuc"
    location = "/opt/eskiu"
    if args.rehearsal:
        identifier += ".rehearsal"
        location += "-rehearsal"
    output("pkgbuild", "--root", args.root, "--identifier", identifier, "--version", args.version,
           "--install-location", location, "--ownership", "recommended", dest)
    files = output("pkgutil", "--payload-files", dest).splitlines()
    if "bin/eskiuc" not in {p.removeprefix("./") for p in files}:
        raise ValueError("Installer payload lacks compiler")
    print(f"Checked {count} signed binaries. Unsigned installer: {dest}")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.stdout or str(error)) from error
    except (OSError, ValueError) as error:
        raise SystemExit(str(error)) from error
