"""Exercise the emitted code, including real failures, natively or via QEMU."""
import os
from pathlib import Path
import resource
import signal
import subprocess
import sys
import tempfile

fixtures = Path(__file__).resolve().parent / "sanitizers"

root = Path(__file__).resolve().parents[2]
driver = Path(os.getenv("ESKIUC_LLVM_C", root / "build/eskiuc-esk-llvm")).resolve()
resource.setrlimit(resource.RLIMIT_CORE, (0, 0))


def check(work, target, runner):
    exe = work / "bounds"
    env = dict(os.environ, CC="/usr/bin/cc" if sys.platform == "darwin" else "gcc",
               CLANG=str(work / "missing"),
               ASAN_OPTIONS="detect_leaks=0:halt_on_error=1")
    for mode, storage in (("--asan", "stack"), ("--asan", "heap"), ("--ubsan", "stack")):
        src = fixtures / (storage + ".esk")
        cmd = [*runner, exe]
        if runner and mode == "--asan" and os.getenv("ESKIU_ARM64_ASAN_DIR"):
            lib = Path(os.environ["ESKIU_ARM64_ASAN_DIR"]).resolve()
            if not (lib / "libasan.so.8").is_file():
                raise SystemExit(f"Missing {lib}/libasan.so.8")
            # Change the guest's loader path only. Never preload ARM libraries in QEMU.
            cmd = [*runner, "-E", f"LD_LIBRARY_PATH={lib}", exe]
        for level in ("-O0", "-O2"):
            label = f"{target[-1] if target else sys.platform} {mode} {storage} {level}"
            subprocess.run([driver, *target, mode, level, src, "-o", exe], check=True, env=env)
            valid = subprocess.run(cmd, env=env, capture_output=True, timeout=30)
            if valid.returncode:
                hint = " Check ESKIU_ARM64_ASAN_DIR and the guest libasan." if runner and mode == "--asan" else ""
                raise SystemExit(f"{label} valid input failed ({valid.returncode}).{hint} {valid.stderr!r}")
            fail = subprocess.run([*cmd, "a", "b", "c"], capture_output=True, env=env, timeout=30)
            if mode == "--asan":
                ok = fail.returncode != 0 and f"AddressSanitizer: {storage}-buffer-overflow".encode() in fail.stderr
            else:
                ok = fail.returncode in (-signal.SIGILL, -signal.SIGTRAP)
            if not ok:
                raise SystemExit(f"{label} unexpected exit {fail.returncode} {fail.stderr!r}")
            print("ok", label)


with tempfile.TemporaryDirectory() as directory:
    check(Path(directory), [], [])
    if os.getenv("ESKIU_TEST_AARCH64") == "1":
        check(Path(directory), ["--target", "aarch64-linux-gnu"],
              ["qemu-aarch64", "-L", os.getenv("QEMU_LD_PREFIX", "/usr/aarch64-linux-gnu")])
