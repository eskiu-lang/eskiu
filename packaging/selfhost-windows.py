"""Package the MinGW candidate with its transitive DLLs and runtime notices."""
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

root = Path(__file__).resolve().parents[1]
driver, prefix, archive = map(Path, sys.argv[1:])
dlls = {p.name.lower(): p for p in (prefix / "bin").glob("*.dll")}
system = set("advapi32 bcrypt kernel32 msvcrt ntdll ole32 shell32 user32 ws2_32 "
             "version oleaut32 psapi shlwapi rpcrt4 dbghelp gdi32 crypt32".split())
files = {"bin/eskiuc.exe": driver, "share/licenses/Eskiu/LICENSE": root / "LICENSE"}
pending = [driver]
while pending:
    binary = pending.pop()
    info = subprocess.check_output([os.getenv("LLVM_READOBJ", "llvm-readobj"),
                                    "--coff-imports", binary], text=True)
    if "Format: COFF-x86-64" not in info:
        raise SystemExit(f"Expected Windows x64 binary: {binary}")
    for name in re.findall(r"^  Name: (\S+)", info, re.M):
        key = name.lower()
        if key.startswith(("api-ms-win-", "ext-ms-win-")) or key.removesuffix(".dll") in system:
            continue
        if key not in dlls:
            raise SystemExit(f"Missing dependency of {binary.name}: {name}")
        dep = dlls[key]
        entry = "bin/" + dep.name
        if entry not in files:
            files[entry] = dep
            pending.append(dep)

if not any(name.lower().startswith("bin/libllvm") for name in files):
    raise SystemExit("Expected a shared LLVM dependency")
trees = [(root / "stdlib", "lib/eskiu/stdlib")]
# Include only notices for the candidate toolchain, never an entire local prefix.
for package in ("llvm-libs", "libffi", "libgcc", "libiconv", "libstdc++",
                "libwinpthread", "libxml2", "zlib", "zstd", "crt"):
    dest = "share/licenses/" + package
    trees.append((prefix / dest, dest))
for source, dest in trees:
    if not source.is_dir():
        raise SystemExit(f"Missing package tree: {source}")
    for p in source.rglob("*"):
        if p.is_file():
            files[dest + "/" + p.relative_to(source).as_posix()] = p

archive.parent.mkdir(parents=True, exist_ok=True)
with ZipFile(archive, "w") as output:
    for name, path in sorted(files.items()):
        output.writestr(ZipInfo(name), path.read_bytes(), compress_type=ZIP_DEFLATED)
with ZipFile(archive) as output:
    bad = output.testzip()
    if bad:
        raise SystemExit(f"Corrupt ZIP member: {bad}")
digest = hashlib.sha256(archive.read_bytes()).hexdigest()
Path(str(archive) + ".sha256").write_bytes(f"{digest}  {archive.name}\n".encode("utf-8"))
print(digest, archive)
