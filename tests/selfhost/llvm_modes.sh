#!/usr/bin/env bash
# Run against either a build tree or the relocated compiler.
set -euo pipefail
cd "$(dirname "$0")/../.."
driver=$(realpath "${ESKIUC_LLVM_C:-build/eskiuc-esk-llvm}")
readobj=${LLVM_READOBJ:-llvm-readobj-22}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp tests/{for_initializers,error_exit_order}.{esk,expected} "$work/"
cd "$work"
unset ESKIU_TARGET_CC
export CC=gcc CLANG="$work/unavailable" TMPDIR="$work/tmp"
mkdir "$TMPDIR"
# An unrelated llvm-ar beside CLANG must never affect the LLVM candidate.
printf '#!/bin/sh\nexit 91\n' >llvm-ar
chmod +x llvm-ar
cat >data.esk <<'SRC'
int x = 4;
export int read_x(){return x;}
export string greeting(){return "hello";}
SRC

"$driver" -c data.esk -o regular.o
"$driver" -c data.esk -o - >stream.o
cmp regular.o stream.o
AR="$(command -v ar)" "$driver" data.esk -o libdata.a
ar t libdata.a >members
grep -q '\.o$' members
ESKIU_TARGET_CC=gcc "$driver" --target "$(uname -m)-linux-gnu" for_initializers.esk -o explicit
./explicit >out
diff -u for_initializers.expected out
for model in ropi rwpi ropi-rwpi; do
    "$driver" --target armv7-none-eabi --freestanding --reloc "$model" data.esk -o model.o
    "$readobj" --relocations model.o >relocs
    if [[ $model != rwpi ]]; then grep -q 'R_ARM_MOVW_PREL_NC' relocs; fi
    if [[ $model != ropi ]]; then grep -q 'R_ARM_MOVW_BREL_NC' relocs; fi
done
"$driver" --target thumbv7em-none-eabi --mcpu cortex-m4 --freestanding data.esk -o thumb.o
"$driver" --target x86_64-apple-macos11 --reloc dynamic-no-pic -c data.esk -o apple.o
"$readobj" --file-headers apple.o >header
grep -q '^Format: Mach-O' header
for target in arm64-apple-macos11 x86_64-w64-windows-gnu; do
    "$driver" --target "$target" --asan -c data.esk -o san.o
    "$readobj" --symbols san.o >symbols
    grep -q '__asan_init' symbols
done
for target in aarch64-linux-android24 arm64-apple-ios15.0 arm64-apple-xros1.0 wasm32-unknown-emscripten; do
    "$driver" --target "$target" -c data.esk -o sdk.o
    "$readobj" --file-headers sdk.o >header
    case "$target" in
        wasm*) grep -q '^Format: WASM' header ;;
        *apple*) grep -q '^Format: Mach-O' header ;;
        *) grep -q '^Format: elf64-littleaarch64' header ;;
    esac
done
for level in -O0 -O2; do
    "$driver" --backend=eir "$level" for_initializers.esk -o eir
    ./eir >out
    diff -u for_initializers.expected out
    if [[ ${ESKIU_TEST_AARCH64:-0} == 1 ]]; then
        "$driver" --backend=eir --target aarch64-linux-gnu "$level" error_exit_order.esk -o arm
        qemu-aarch64 -L "${QEMU_LD_PREFIX:-/usr/aarch64-linux-gnu}" ./arm >out
        diff -u error_exit_order.expected out
    fi
done

reject() {
    local message=$1
    shift
    if "$driver" "$@" data.esk -o refused 2>err; then exit 1; fi
    grep -Fq "$message" err
    test ! -e refused
}
reject 'invalid relocation' --reloc ropi -c
reject 'unsupported CPU' --mcpu no-such-cpu -c
reject 'unsupported CPU' --mattr +no-such-feature -c
reject 'unsupported LLVM candidate target' --target bogus -c
reject 'ESKIU_TARGET_CC' --target wasm32-wasi
reject 'ASan requires' --freestanding --asan
test -z "$(ls -A "$TMPDIR")"
echo 'ok  LLVM special modes, EIR and unsupported combinations'
