#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
driver=${ESKIUC_LLVM_C:-build/eskiuc-esk-llvm}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export CC=gcc CLANG="$work/no-clang"
for abi in clang gcc; do
    cc=gcc
    if [[ $abi == clang ]]; then cc=${REFERENCE_CLANG:-clang-22}; fi
    for name in bitfield_unnamed_c bitfield_c_layout bitfield_enum_c c_abi_struct c_abi_union; do
        "$cc" -c "tests/$name.c" -o "$work/ref.o"
        for opt in -O0 -O2; do
            "$driver" "--c-abi=$abi" "$opt" "tests/$name.esk" --link-arg "$work/ref.o" -o "$work/prog"
            "$work/prog" >"$work/out"
            diff -u "tests/$name.expected" "$work/out"
        done
        echo "ok  $abi $name"
    done
done
for target in --c-abi=invalid '--c-abi=gcc --target aarch64-linux-gnu'; do
    status=0
    "$driver" $target -c tests/for_initializers.esk -o "$work/bad.o" 2>"$work/err" || status=$?
    test "$status" = 2
    grep -q 'error: --c-abi' "$work/err"
done
