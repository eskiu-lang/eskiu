#!/usr/bin/env bash
# Collect a repeatable Clang source-coverage sample of the C++ compiler.
set -euo pipefail
cd "$(dirname "$0")/.."
export ESKIU_ROOT="$PWD" ESKIU_NO_CACHE=1
bin=${ESKIUC:-build-coverage/eskiuc}
out=${COVERAGE_DIR:-build-coverage/report}
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# %m merges invocations of the same binary without mixing previous runs.
export LLVM_PROFILE_FILE="$tmp/%m.profraw"

for name in for_initializers template_vs_compare template_rshift_backtrack \
            template_inference_composite traits_multi closure_escape \
            async_closure_env alloc_with either_stdlib question_other_value defer_unwind; do
    for opt in -O0 -O2; do
        "$bin" "$opt" "tests/$name.esk" -o "$tmp/program"
        "$tmp/program" > "$tmp/output"
        diff -u "tests/$name.expected" "$tmp/output"
    done
done
for name in constraint_inferred_unsat closure_captured_assign question_type_args \
            closure_param_local_lambda_escapes generic_uninferable; do
    src=tests/errors/$name.esk
    expected=$(sed -n '1s|^// EXPECT-ERROR: ||p' "$src")
    rc=0
    "$bin" --test-typechecker "$src" > "$tmp/error" 2>&1 || rc=$?
    if [[ $rc != 1 || -z $expected ]] || ! grep -Fq -- "$expected" "$tmp/error"; then
        cat "$tmp/error" >&2; exit 1
    fi
done
# Exercise a large input. This measures the seed compiling Eskiu, not the resulting program.
"$bin" -c selfhost/esk_main.esk -o "$tmp/selfhost.o"

"${LLVM_PROFDATA:-llvm-profdata}" merge -sparse "$tmp"/*.profraw -o "$tmp/compiler.profdata"
# Restrict the denominator to tracked C++ files (including inlined project headers).
mapfile -t sources < <(git ls-files -- '*.cpp' '*.h' | sed "s|^|$PWD/|")
(( ${#sources[@]} > 0 ))
cov=("${LLVM_COV:-llvm-cov}")
args=("$bin" "-instr-profile=$tmp/compiler.profdata" "${sources[@]}")
"${cov[@]}" report "${args[@]}" | tee "$out/summary.txt"
"${cov[@]}" export -summary-only "${args[@]}" > "$out/summary.json"
"${cov[@]}" show -format=html -output-dir="$out/html" "${args[@]}"
python3 - "$out/summary.json" <<'PY'
import json, sys
with open(sys.argv[1]) as report:
    totals = json.load(report)["data"][0]["totals"]
for metric in ("lines", "branches"):
    if not totals[metric]["covered"]:
        sys.exit("empty compiler coverage: " + metric)
PY
