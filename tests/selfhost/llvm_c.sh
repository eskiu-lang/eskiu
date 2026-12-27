#!/usr/bin/env bash
# LLVM emits the objects. GCC supplies the Linux startup files and linker.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export ESKIU_ROOT=$PWD CLANG="$work/unavailable" CC=gcc
driver=${ESKIUC_LLVM_C:-build/eskiuc-esk-llvm}
mkdir "$work/tmp"
export TMPDIR="$work/tmp"
for level in -O0 -O1 -O2 -O3; do
    for name in for_initializers closure_forward_lifetime bounded_inference error_exit_order atomic_publication pragma_link; do
        "$driver" "$level" "tests/$name.esk" -o "$work/test program"
        "$work/test program" >"$work/out"
        diff -u "tests/$name.expected" "$work/out"
    done
    echo "ok  native link $level"
done

python3 tests/selfhost/llvm_sanitizers.py
tests/selfhost/llvm_modes.sh
"$driver" --safe -O2 tests/for_initializers.esk -o "$work/safe"
"$work/safe" >"$work/out"
diff -u tests/for_initializers.expected "$work/out"
echo 'export int double_it(int x){return x+x;}' >"$work/free.esk"
"$driver" --freestanding -O2 --target arm64-apple-macos11 "$work/free.esk" -o "$work/free.o"
"${LLVM_READOBJ:-llvm-readobj-22}" --file-headers "$work/free.o" >"$work/header"
grep -Fx 'Format: Mach-O arm64' "$work/header"

# Both archives and shared objects must be consumable by another compilation.
echo 'export int answer() { return 42; }' > "$work/lib.esk"
echo 'extern int answer(); int main(){return answer() - 42;}' > "$work/use.esk"
for suffix in a so; do
    "$driver" "$work/lib.esk" -o "$work/libanswer.$suffix"
    "$driver" "$work/use.esk" --link-arg "$work/libanswer.$suffix" -o "$work/use"
    "$work/use"
done
"$driver" -c --reloc static tests/for_initializers.esk -o "$work/static.o"
"$driver" -c --reloc pic tests/for_initializers.esk -o "$work/pic.o"
"$driver" -c --reloc pic tests/for_initializers.esk -o "$work/repeated.o"
cmp "$work/pic.o" "$work/repeated.o"

"$driver" --mcpu native -c tests/for_initializers.esk -o "$work/native.o"
"$driver" --target x86_64-linux-gnu --mcpu x86-64-v2 --mattr +avx,-avx2 \
    -c tests/for_initializers.esk -o "$work/x86.o"
"$driver" --target aarch64-linux-gnu --mcpu cortex-a53 --mattr +crc \
    -c tests/for_initializers.esk -o "$work/tuned.o"

# Verify the object format, not just the exit code.
for triple in x86_64-linux-gnu aarch64-linux-gnu i686-linux-gnu wasm32-wasi wasm32-unknown-unknown \
              arm64-apple-macos11 x86_64-apple-macos11 x86_64-w64-windows-gnu; do
    "$driver" -c -O2 --target "$triple" tests/for_initializers.esk -o "$work/$triple.o"
    case "$triple" in
        x86_64*) arch=x86_64 ;;
        aarch64*|arm64*) arch=aarch64 ;;
        i686*) arch=i386 ;;
        wasm32*) arch=wasm32 ;;
    esac
    "${LLVM_READOBJ:-llvm-readobj-22}" --file-headers "$work/$triple.o" >"$work/header"
    grep -Fx "Arch: $arch" "$work/header"
    case "$triple" in
        *apple*) grep '^Format: Mach-O' "$work/header" ;;
        *windows*) grep -Fx 'Format: COFF-x86-64' "$work/header" ;;
    esac
done
if [[ ${ESKIU_TEST_AARCH64:-0} == 1 ]]; then
    "$driver" --target aarch64-linux-gnu --ubsan -O2 tests/for_initializers.esk -o "$work/arm"
    qemu-aarch64 -L "${QEMU_LD_PREFIX:-/usr/aarch64-linux-gnu}" "$work/arm" >"$work/out"
    diff -u tests/for_initializers.expected "$work/out"
fi

# Rebuild the LLVM driver itself, including its libLLVM link, without clang.
lib=$("${LLVM_CONFIG:-llvm-config-22}" --libdir)/libLLVM.so
"$driver" selfhost/esk_main_llvm.esk --link-arg "$lib" -o "$work/compiler"
"$work/compiler" run tests/for_initializers.esk >"$work/out"
diff -u tests/for_initializers.expected "$work/out"
ESKIUC_SELFHOST="$work/compiler" python3 -B tests/selfhost/grammar.py

if "$driver" -c tests/for_initializers.esk -o "$work/pic.o/out.o" 2>"$work/error"; then
    echo "FAIL  LLVM treated a regular file as a directory"
    exit 1
fi
grep -q '^error: LLVM:' "$work/error"
if "$driver" "$work/use.esk" -o "$work/unresolved" 2>"$work/error"; then
    echo "FAIL  unresolved symbol accepted"
    exit 1
fi
grep -q 'native linker' "$work/error"
test -z "$(ls -A "$TMPDIR")"
