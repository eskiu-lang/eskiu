"""Linux source-line coverage for the LLVM C API compiler and stdlib fixtures."""
from collections import defaultdict
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
COMPILER = """for_initializers template_vs_compare template_rshift_backtrack
template_inference_composite traits_multi closure_escape
alloc_with defer_unwind math""".split()
LIBRARY = """either_stdlib question_other_value error_exit_order json json_build json_strict
json_parse_numbers regex regex_class_range list_script map_generic bytes base64
csv csv_reader url path sort alloc atomic async_channel async_await_struct
async_closure_env datetime hash hpack http2_frame multipart random sysheap uuid
threading env_get_int dotenv""".split()
INVALID = "constraint_inferred_unsat closure_captured_assign question_type_args".split()


def run(*args, **env):
    return subprocess.run(args, env={**os.environ, **env}, check=True,
                          stdout=subprocess.PIPE).stdout


def instrument(tmp, name, source, *links):
    binary = tmp / name
    sites = binary.with_suffix(".map")
    hits = binary.with_suffix(".hits")
    run(os.getenv("ESKIUC", "build-source-coverage/eskiuc"), "-O0", source,
        "--link-arg", tmp / "hits.o", *links, "-o", binary, ESKIU_COVERAGE_MAP=str(sites))
    if not sites.is_file() or not sites.stat().st_size:
        raise SystemExit("Build the seed with -DESKIU_SOURCE_COVERAGE=ON and disable caching")
    hits.write_bytes(bytes(len(sites.read_text().splitlines())))
    return binary, {"ESKIU_COVERAGE_HITS": str(hits)}


def collect(binary, group, lines):
    sites = binary.with_suffix(".map").read_text().splitlines()
    hits = binary.with_suffix(".hits").read_bytes()
    if len(sites) != len(hits) or not any(hits) or max(hits) != 1:
        raise SystemExit(f"Invalid or empty execution data for {binary.name}")
    paths = {}
    for site, hit in zip(sites, hits):
        number, path = site.split("\t", 1)
        if path not in paths:
            paths[path] = Path(path).resolve().relative_to(ROOT)
        source = paths[path]
        if source.parts[0] == group:
            lines[str(source)][int(number)] |= hit


def summarize(group, lines):
    files = {}
    covered = total = 0
    for path in sorted((ROOT / group).rglob("*.esk")):
        name = str(path.relative_to(ROOT))
        probes = lines.get(name, {})
        if probes and not 1 <= min(probes) <= max(probes) <= len(path.read_bytes().splitlines()):
            raise SystemExit(f"Out-of-range source location in {name}")
        files[name] = {"hit": sorted(n for n in probes if probes[n]),
                       "missed": sorted(n for n in probes if not probes[n])}
        covered += sum(probes.values())
        total += len(probes)
    if not covered or lines.keys() - files.keys():
        raise SystemExit(f"Unexpected coverage for {group}")
    return {"covered": covered, "instrumented": total, "percent": round(100 * covered / total, 2),
            "files_instrumented": len(lines), "files_found": len(files), "files": files}


def check_output(name, binary, env):
    if run(binary, **env) != Path(f"tests/{name}.expected").read_bytes():
        raise SystemExit(f"Unexpected output from {name} ({binary.name})")


def verify_probes(tmp):
    # A known taken and untaken path verifies source attribution, independently
    # of how much of the real corpus happens to run.
    code = tmp / "control.esk"
    code.write_text("""int probe(int x) {
    if (x) {
        return 9;
    }
    return 0;
}
int main() {
    return probe(0);
}
""")
    binary, env = instrument(tmp, "control", code)
    run(binary, **env)
    locations = binary.with_suffix(".map").read_text().splitlines()
    expected = {f"{line}\t{code}": hit for line, hit in [(2, 1), (3, 0), (5, 1), (8, 1)]}
    hits = binary.with_suffix(".hits").read_bytes()
    if len(locations) != len(expected) or dict(zip(locations, hits)) != expected:
        raise SystemExit(f"Coverage control mismatch: {locations}, {hits!r}")


def sample(tmp):
    llvm = os.getenv("ESKIU_COVERAGE_LLVM", "-lLLVM")
    run(os.getenv("CC", "gcc"), "-std=c11", "-O2", "-c", "tests/coverage/hits.c",
        "-o", tmp / "hits.o")
    verify_probes(tmp)
    driver, env = instrument(tmp, "driver", "selfhost/esk_main_llvm.esk", "--link-arg", llvm)
    for name in COMPILER + LIBRARY:
        program = tmp / "program"
        run(driver, "-O0", f"tests/{name}.esk", "-o", program, **env)
        check_output(name, program, {})
        program.unlink()
    for name in INVALID:
        src = Path(f"tests/errors/{name}.esk")
        expected = src.read_text().splitlines()[0].split("// EXPECT-ERROR: ")[1]
        result = subprocess.run([driver, "-c", src, "-o", tmp / "invalid.o"],
                                env={**os.environ, **env}, capture_output=True, text=True)
        if result.returncode != 1 or not expected or expected not in result.stderr:
            raise SystemExit(f"Unexpected rejection for {name}: {result.stderr}")
    run(driver, "-c", "selfhost/esk_main.esk", "-o", tmp / "compiler.o", **env)
    if not (tmp / "compiler.o").stat().st_size:
        raise SystemExit("Empty compiler object")
    compiler = defaultdict(lambda: defaultdict(int))
    collect(driver, "selfhost", compiler)

    # Only count library lines executed by the fixtures, never by the driver.
    library = defaultdict(lambda: defaultdict(int))
    for name in LIBRARY:
        binary, env = instrument(tmp, name, f"tests/{name}.esk")
        check_output(name, binary, env)
        collect(binary, "stdlib", library)
    return {
        "selfhost": dict(summarize("selfhost", compiler), programs=COMPILER + LIBRARY,
                         rejected=INVALID, object="selfhost/esk_main.esk"),
        "stdlib": dict(summarize("stdlib", library), programs=LIBRARY),
    }


if __name__ == "__main__":
    os.chdir(ROOT)
    os.environ.update(ESKIU_ROOT=str(ROOT), ESKIU_NO_CACHE="1")
    for key in ("ESKIU_COVERAGE_MAP", "ESKIU_COVERAGE_HITS", "ESKIU_CACHE"):
        os.environ.pop(key, None)
    with tempfile.TemporaryDirectory() as directory:
        report = sample(Path(directory))
    out = Path(os.getenv("COVERAGE_DIR", "build-source-coverage/report"))
    out.mkdir(parents=True, exist_ok=True)
    (out / "eskiu.json").write_text(json.dumps(report, indent=2) + "\n")
    for group, data in report.items():
        print(group, data["covered"], "/", data["instrumented"], f"({data['percent']}%)",
              data["files_instrumented"], "of", data["files_found"], "files instrumented")
