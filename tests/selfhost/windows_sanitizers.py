"""Run the Windows candidate and its instrumented PE programs on Windows or Wine."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

fixtures = Path(__file__).resolve().parent / "sanitizers"

driver = Path(os.environ["ESKIUC_LLVM_C"]).resolve()
prefix = Path(os.environ["ESKIU_WIN_RT"]).resolve()
imports = list((prefix / "lib/clang").glob("*/lib/windows/libclang_rt.asan_dynamic-x86_64.dll.a"))
if len(imports) != 1:
    raise SystemExit("ESKIU_WIN_RT must contain exactly one matching x64 compiler-rt installation")
libs = imports[0].parent
native = os.name == "nt"
runner = [] if native else [os.environ.get("WINE", "wine64")]
gcc = os.getenv("MINGW_CC", "gcc" if native else "x86_64-w64-mingw32-gcc")
env = dict(os.environ, CLANG="missing-clang", ASAN_OPTIONS="detect_leaks=0:halt_on_error=1:symbolize=0")
env.pop("ESKIU_ROOT", None)


def run(args, **options):
    return subprocess.run(args, cwd=work, env=env, timeout=90, **options)


with tempfile.TemporaryDirectory() as directory:
    work = Path(directory)
    # MinGW ld ignores the ASan thunk's COFF directives. Select LLD only
    # for this test without changing the installed toolchain.
    lld = shutil.which("ld.lld")
    if not lld:
        raise SystemExit("ld.lld is required")
    if native:
        shutil.copyfile(lld, work / "ld.exe")
    else:
        (work / "ld").symlink_to(lld)
    for dll in ("libclang_rt.asan_dynamic-x86_64.dll", "libc++.dll", "libunwind.dll"):
        shutil.copyfile(prefix / "bin" / dll, work / dll)
    for mode, storage in (("--asan", "stack"), ("--asan", "heap"), ("--ubsan", "stack")):
        src = fixtures / (storage + ".esk")
        shutil.copyfile(src, work / "bounds.esk")
        for level in ("-O0", "-O2"):
            run([*runner, driver, mode, level, "-c", "bounds.esk", "-o", "bounds.o"], check=True)
            args = [gcc, "bounds.o", "-o", "bounds.exe"]
            if mode == "--asan":
                # MSYS2 CLANG64 intercepts UCRT allocations. The legacy MSVCRT
                # can pass the stack test while missing heap overflows.
                args += ["-B./", "-L" + str(libs), "-Wl,--whole-archive",
                         "-lclang_rt.asan_dynamic_runtime_thunk-x86_64",
                         "-Wl,--no-whole-archive", "-lclang_rt.asan_dynamic-x86_64", "-lucrt"]
            run(args, check=True)
            cmd = [*runner, work / "bounds.exe"]
            run(cmd, check=True)
            bad = run([*cmd, "a", "b", "c"], capture_output=True)
            report = bad.stderr + bad.stdout
            if mode == "--asan":
                detected = f"AddressSanitizer: {storage}-buffer-overflow".encode() in report
            elif native:
                detected = bad.returncode & 0xffffffff == 0xc000001d
            else:
                detected = b"illegal instruction" in report.lower() or b"c000001d" in report.lower()
            if not bad.returncode or not detected:
                raise SystemExit(f"{mode} {storage} {level} unexpected exit {bad.returncode}: {report[:500]!r}")
            print("ok", "Windows" if native else "Wine", mode, storage, level, flush=True)
