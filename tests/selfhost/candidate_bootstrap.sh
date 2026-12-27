#!/usr/bin/env bash
# Rebuild in disjoint source trees and compare artifacts at each boundary.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
seed=$(realpath "${ESKIUC_LLVM_C:-build/eskiuc-esk-llvm}")
llvm=$("${LLVM_CONFIG:-llvm-config-22}" --libdir)/libLLVM.so
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export CC=gcc CLANG="$work/no-clang" LC_ALL=C
for dir in first second; do
    mkdir -p "$work/$dir/tmp"
    cp -R selfhost stdlib "$work/$dir/"
    (
        cd "$work/$dir"
        export ESKIU_ROOT=$PWD TMPDIR=$PWD/tmp
        prev=$seed
        for stage in 1 2; do
            src=selfhost/esk_main_llvm.esk
            "$prev" --test-codegen "$src" >"stage$stage.ll"
            "$prev" -c "$src" -o "stage$stage.o"
            "$prev" -O2 "$src" --link-arg "$llvm" --link-arg '-Wl,-rpath,$ORIGIN/../lib/eskiu' -o "stage$stage"
            prev=$PWD/stage$stage
        done
        for suffix in .ll .o ''; do
            cmp "stage1$suffix" "stage2$suffix"
        done
        "$prev" run "$root/tests/for_initializers.esk" >out
        diff -u "$root/tests/for_initializers.expected" out
        ESKIUC_LLVM_C="$prev" "$root/packaging/selfhost-linux.sh" "$PWD/candidate.tar.gz"
    )
done
for artifact in stage2.ll stage2.o stage2 candidate.tar.gz; do
    cmp "$work/first/$artifact" "$work/second/$artifact"
    sha256sum "$work/first/$artifact"
done
echo 'ok  LLVM driver fixed point and independent package rebuilds'
# Only expose the artifact after every comparison succeeded.
if [[ -n ${1:-} ]]; then
    mkdir -p "$(dirname "$1")"
    cp "$work/first/candidate.tar.gz" "$1"
    (cd "$(dirname "$1")" && sha256sum "$(basename "$1")") > "$1.sha256"
fi
