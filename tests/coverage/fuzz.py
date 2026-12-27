"""Replay the 3.5 corpus with line probes and compare against a 3.4 report."""
from collections import defaultdict
import json
import os
from pathlib import Path
from types import SimpleNamespace
import sys
import tempfile

from eskiu import ROOT, collect, instrument, run

sys.path.insert(0, str(ROOT / "tests/fuzz"))
from stdlib_fuzz import fuzz_target


def delta(baseline, lines):
    # Keep the original denominator. Do not count newly emitted lines as misses recovered.
    result = {}
    for name, probes in sorted(lines.items()):
        recovered = sorted(set(baseline["files"][name]["missed"]) &
                           {n for n, hit in probes.items() if hit})
        if recovered:
            result[name] = recovered
    return result


def replay(tmp):
    run(os.getenv("CC", "gcc"), "-std=c11", "-O2", "-c", "tests/coverage/hits.c",
        "-o", tmp / "hits.o")
    compiler = defaultdict(lambda: defaultdict(int))
    library = defaultdict(lambda: defaultdict(int))
    driver, env = instrument(tmp, "driver", "selfhost/esk_main_llvm.esk", "--link-arg",
                             os.getenv("ESKIU_COVERAGE_LLVM", "-lLLVM"))
    run(sys.executable, "tests/fuzz/selfhost_tools.py", "--selfhost", driver,
        "--eskiuc", os.getenv("ESKIUC", "build-source-coverage/eskiuc"),
        "--seed", "35", "--iterations", "300", **env)
    collect(driver, "selfhost", compiler)
    args = SimpleNamespace(seed=35, inputs=20000, batch=250, seconds=0, timeout=60, max_findings=1)
    for name in ("glob", "time_parse", "url"):
        binary, env = instrument(tmp, name, f"tests/fuzz/stdlib/{name}_fuzz.esk")
        os.environ.update(env)
        try:
            if fuzz_target(args, name, binary, tmp):
                raise SystemExit(f"Coverage replay failed for {name}")
        finally:
            del os.environ["ESKIU_COVERAGE_HITS"]
        collect(binary, "stdlib", library)
    return {"selfhost": compiler, "stdlib": library}


if __name__ == "__main__":
    os.chdir(ROOT)
    os.environ.update(ESKIU_ROOT=str(ROOT), ESKIU_NO_CACHE="1", TZ="UTC")
    for key in ("ESKIU_COVERAGE_MAP", "ESKIU_COVERAGE_HITS", "ESKIU_CACHE"):
        os.environ.pop(key, None)
    out = Path(os.getenv("COVERAGE_DIR", "build-source-coverage/report"))
    baseline = json.loads((out / "eskiu.json").read_text())
    with tempfile.TemporaryDirectory() as directory:
        hits = replay(Path(directory))
    report = {group: delta(baseline[group], lines) for group, lines in hits.items()}
    for group, files in report.items():
        print(group, sum(map(len, files.values())), "previously missed lines executed")
    (out / "fuzz.json").write_text(json.dumps(report, indent=2) + "\n")
