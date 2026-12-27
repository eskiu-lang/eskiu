"""Compare compiler object builds on Linux or macOS. Write one JSON report to stdout."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import statistics
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
INPUTS = {"small": "tests/closure_escape.esk", "large": "selfhost/esk_main.esk"}
FLAGS = ["-O0", "-c"]


def digest(path):
    # Avoid raising the parent's RSS high-water mark before spawning small jobs.
    checksum = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(65536), b""):
            checksum.update(block)
    return checksum.hexdigest()


def measure(compiler, source, output, env):
    # wait4 returns usage for this invocation, unlike cumulative RUSAGE_CHILDREN.
    argv = [str(compiler), *FLAGS, source, "-o", str(output)]
    start = time.perf_counter_ns()
    pid = os.posix_spawn(argv[0], argv, env)
    _, status, usage = os.wait4(pid, 0)
    elapsed = time.perf_counter_ns() - start
    if status or not output.is_file() or not output.stat().st_size:
        raise SystemExit(f"Object build failed: {argv} (wait status {status})")
    scale = 1024 ** 2 if platform.system() == "Darwin" else 1024
    return {"elapsed_ms": elapsed / 1e6, "peak_rss_mib": usage.ru_maxrss / scale}


def cpu_model():
    if platform.system() == "Darwin":
        return subprocess.check_output(["sysctl", "-n", "machdep.cpu.brand_string"], text=True).strip()
    info = Path("/proc/cpuinfo")
    if info.exists():
        for line in info.read_text().splitlines():
            if line.startswith("model name"):
                return line.partition(":")[2].strip()
    return platform.machine()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=Path, default=os.getenv("ESKIUC", "build/eskiuc"))
    parser.add_argument("--selfhost", type=Path,
                        default=os.getenv("ESKIUC_SELFHOST", "build/eskiuc-esk-llvm"))
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--toolchain", required=True, help="LLVM version and compiler build details")
    args = parser.parse_args()
    if args.runs < 3 or platform.system() not in ("Linux", "Darwin"):
        parser.error("Use Linux or macOS and at least three measured runs")
    compilers = {"seed": args.seed.resolve(strict=True), "selfhost": args.selfhost.resolve(strict=True)}
    os.chdir(ROOT)
    env = dict(os.environ, ESKIU_ROOT=str(ROOT), ESKIU_NO_CACHE="1")
    for key in ("ESKIU_CACHE", "ESKIU_CACHE_DIR", "ESKIU_CACHE_COMPILER_ID", "ESKIU_TIME_PHASES"):
        env.pop(key, None)
    report = {
        "host": platform.platform(), "cpu": cpu_model(), "architecture": platform.machine(),
        "toolchain": args.toolchain, "flags": FLAGS, "runs": args.runs,
        "cache": "ESKIU_NO_CACHE=1, one discarded warmup per compiler and input, OS cache retained",
        "compilers": {}, "inputs": {},
    }
    for name, path in compilers.items():
        version = subprocess.check_output([path, "--version"], env=env, text=True).strip()
        report["compilers"][name] = {"version": version, "sha256": digest(path)}
    if report["compilers"]["seed"]["sha256"] == report["compilers"]["selfhost"]["sha256"]:
        parser.error("Expected two distinct compiler binaries")
    with tempfile.TemporaryDirectory() as directory:
        for size, source in INPUTS.items():
            samples = {name: [] for name in compilers}
            results = {"source": source, "sha256": digest(Path(source))}
            for iteration in range(args.runs + 1):
                order = list(compilers)
                if iteration % 2:
                    order.reverse()
                for name in order:
                    output = Path(directory) / f"{size}-{name}-{iteration}.o"
                    sample = measure(compilers[name], source, output, env)
                    if iteration:
                        samples[name].append(sample)
            for name, runs in samples.items():
                results[name] = {
                    "median_ms": statistics.median(r["elapsed_ms"] for r in runs),
                    "max_peak_rss_mib": max(r["peak_rss_mib"] for r in runs),
                    "samples": runs,
                }
            report["inputs"][size] = results
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
