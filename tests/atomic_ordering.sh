#!/usr/bin/env bash
# Check spec §11.9 directly. A missing acquire can go unnoticed on x86-64.
set -euo pipefail
cd "$(dirname "$0")/.."
export ESKIU_ROOT="${ESKIU_ROOT:-$PWD}"
ir=$(mktemp)
trap 'rm -f "$ir"' EXIT

require_order() {
    if ! grep -Eq "$1" "$ir"; then
        echo "FAIL $compiler $fixture: missing IR pattern $1" >&2
        exit 1
    fi
}

for compiler in "${ESKIUC:-build/eskiuc}" "${ESKIUC_SELFHOST:-build/eskiuc-esk}"; do
    for fixture in atomic_publication atomic_wide atomic_relaxed; do
        "$compiler" --test-codegen "tests/$fixture.esk" > "$ir"
        case $fixture in
            atomic_publication)
                require_order 'store atomic .*@ready release'
                require_order 'load atomic .*@ready acquire' ;;
            atomic_wide)
                require_order 'atomicrmw add .*@counter.* acq_rel'
                require_order 'cmpxchg .*@big.* acq_rel acquire'
                require_order 'cmpxchg .*@slot.* acq_rel acquire'
                require_order 'fence seq_cst' ;;
            atomic_relaxed)
                require_order 'store atomic .*@flag monotonic'
                require_order 'load atomic .*@flag monotonic'
                require_order 'atomicrmw .*@flag.* monotonic'
                require_order 'cmpxchg .*@slot.* monotonic monotonic' ;;
        esac
    done
    echo "Atomic ordering checks passed for $compiler"
done
