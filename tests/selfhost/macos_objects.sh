#!/usr/bin/env bash
# Cross-check the instrumented code without claiming Apple runtime validation.
set -euo pipefail
cd "$(dirname "$0")/../.."
driver=${ESKIUC_LLVM_C:-build/eskiuc-esk-llvm}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export CLANG="$work/no-clang"
for arch in arm64 x86_64; do
    for level in -O0 -O2; do
        for storage in heap stack; do
            "$driver" --target "$arch-apple-macos11" "$level" --asan -c \
                "tests/selfhost/sanitizers/$storage.esk" -o "$work/asan.o"
            "${LLVM_NM:-llvm-nm}" -u "$work/asan.o" >"$work/imports"
            grep -q '___asan_init' "$work/imports"
            grep -q '___asan_report_load4' "$work/imports"
        done
        "$driver" --target "$arch-apple-macos11" "$level" --ubsan -c \
            tests/selfhost/sanitizers/stack.esk -o "$work/bounds.o"
        "${LLVM_OBJDUMP:-llvm-objdump}" -d "$work/bounds.o" >"$work/dis"
        case "$arch" in
            arm64) grep -Eq '[[:space:]]brk[[:space:]]' "$work/dis" ;;
            x86_64) grep -Eq '[[:space:]]ud[12]' "$work/dis" ;;
        esac
        # The bounds trap needs no external symbols. Require a fully resolved link.
        "${LD64_LLD:-ld64.lld}" -arch "$arch" -platform_version macos 11.0 11.0 \
            -dylib -adhoc_codesign "$work/bounds.o" -o "$work/bounds.dylib"
        "${LLVM_OBJDUMP:-llvm-objdump}" --macho --private-headers "$work/bounds.dylib" >"$work/load"
        grep -q LC_CODE_SIGNATURE "$work/load"
        grep -Eq 'platform[[:space:]]+macos' "$work/load"
        echo "ok  $arch $level ASan imports, bounds trap, ad hoc signature command"
    done
done
