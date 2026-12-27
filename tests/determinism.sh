#!/usr/bin/env bash
# Compare independent invocations of each compiler, never IR across implementations.
set -euo pipefail
cd "$(dirname "$0")/.."
seed=${ESKIUC:-build/eskiuc}
self=${ESKIUC_SELFHOST:-build/eskiuc-esk}
export ESKIU_ROOT="${ESKIU_ROOT:-$PWD}"
unset ESKIU_NO_CACHE ESKIU_CACHE ESKIU_CACHE_COMPILER_ID
mkdir -p "${DETERMINISM_DIR:-build/determinism}"
work=$(mktemp -d "${DETERMINISM_DIR:-build/determinism}/run.XXXXXX")
trap 'echo "Determinism files: $work"' EXIT

same() {
    if ! cmp "$1" "$2"; then
        echo "FAIL: $1 differs from $2" >&2
        exit 1
    fi
}

for impl in seed self; do
    compiler=${!impl}
    for name in closure_escape template_inference_composite question_other_value; do
        src=tests/$name.esk
        dir=$work/$impl/$name
        mkdir -p "$dir"
        for run in 1 2 3; do
            "$compiler" --test-codegen "$src" > "$dir/$run.ll" 2> "$dir/$run.err" || {
                cat "$dir/$run.err" >&2; exit 1;
            }
            test -s "$dir/$run.ll"
            same "$dir/1.ll" "$dir/$run.ll"
            same "$dir/1.err" "$dir/$run.err"
        done
        # Only the C++ driver implements the object cache.
        if [[ $impl == seed ]]; then
            for level in 0 2; do
                for run in cold fresh warm; do
                    cache=$dir/cache-$level-fresh
                    if [[ $run == cold ]]; then cache=$dir/cache-$level-cold; fi
                    out=$dir/O$level-$run
                    ESKIU_CACHE_DIR="$cache" "$compiler" --cache --time "-O$level" -c "$src" -o "$out.o" 2>"$out.log" || {
                        cat "$out.log" >&2; exit 1;
                    }
                    state=miss
                    if [[ $run == warm ]]; then state=hit; fi
                    grep -Eq "phase cache +$state " "$out.log" || { cat "$out.log" >&2; exit 1; }
                    test -s "$out.o"
                    same "$dir/O$level-cold.o" "$out.o"
                done
            done
        else
            for level in 0 2; do
                for run in 1 2; do
                    out=$dir/O$level-$run.o
                    "$compiler" "-O$level" -c "$src" -o "$out"
                    test -s "$out"
                done
                same "$dir/O$level-1.o" "$dir/O$level-2.o"
            done
        fi
        echo "stable  $impl $name"
    done
    for run in 1 2 3; do
        rc=0
        log=$work/$impl/invalid-$run.txt
        "$compiler" --test-typechecker tests/errors/constraint_inferred_unsat.esk > "$log" 2>&1 || rc=$?
        [[ $rc == 1 ]] && grep -q 'does not satisfy constraint' "$log" || { cat "$log" >&2; exit 1; }
        same "$work/$impl/invalid-1.txt" "$log"
    done
done
