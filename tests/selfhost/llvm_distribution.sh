#!/usr/bin/env bash
# Verify a relocated Linux archive without a checkout, compiler env or clang.
set -euo pipefail
cd "$(dirname "$0")/../.."
archive=$(realpath "${1:-build/eskiuc-selfhost-linux-$(uname -m).tar.gz}")
(cd "$(dirname "$archive")" && sha256sum -c "$(basename "$archive").sha256")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/prefix" "$work/tools" "$work/project"
tar -xzf "$archive" -C "$work/prefix"
mv "$work/prefix" "$work/installed package"
pkg="$work/installed package"
for tool in gcc as ld ar; do
    ln -s "$(command -v "$tool")" "$work/tools/$tool"
done
clean() {
    env -i PATH="$work/tools" HOME="$work" TMPDIR="$work" "$pkg/bin/eskiuc" "$@"
}
cp tests/{for_initializers,atomic_publication,error_exit_order,pragma_link}.{esk,expected} "$work/project/"
cp -R tests/link_lib "$work/project/"
(
    cd "$work/project"
    clean --version
    clean --backend=eir -O2 for_initializers.esk -o "program with spaces"
    "./program with spaces" >out
    diff -u for_initializers.expected out
    clean -c for_initializers.esk -o - >stream.o
    clean -c for_initializers.esk -o disk.o
    cmp disk.o stream.o
    clean --target thumbv7em-none-eabi --freestanding --reloc ropi-rwpi -c for_initializers.esk -o thumb.o
    LC_ALL=C readelf -h thumb.o | grep -E 'Machine: +ARM$'
    if clean --target wasm32-wasi for_initializers.esk -o app.wasm 2>err; then exit 1; fi
    grep -q ESKIU_TARGET_CC err
    test ! -e app.wasm
    echo 'export int answer(){return 42;}' >lib.esk
    echo 'extern int answer(); int main(){return answer()-42;}' >client.esk
    for suffix in a so; do
        clean lib.esk -o "libanswer.$suffix"
        clean client.esk --link-arg "$PWD/libanswer.$suffix" -o client
        ./client
    done
    for name in atomic_publication error_exit_order pragma_link; do
        clean run "$name.esk" >out
        diff -u "$name.expected" out
        clean -O2 "$name.esk" -o app
        ./app >out
        diff -u "$name.expected" out
    done
    clean --target aarch64-linux-gnu -c pragma_link.esk -o arm.o
    LC_ALL=C readelf -h arm.o | grep -E 'Machine: +AArch64'
    clean -c pragma_link.esk -o host.o
    clean pragma_link.esk -o libsample.a
    ar t libsample.a | grep -E '\.o$'
    echo 'int main(){return 41;}' > status.esk
    status=0
    clean run status.esk || status=$?
    test "$status" = 41
)
# Run the detector from the installation, with no build-tree loader or source overrides.
env -u ESKIU_ROOT -u LD_LIBRARY_PATH ESKIUC_LLVM_C="$pkg/bin/eskiuc" \
    python3 tests/selfhost/llvm_sanitizers.py
echo 'ok  relocated compiler with bundled LLVM, installed stdlib and GCC'
if [[ ${ESKIU_TEST_INSTALLED_CORPUS:-0} == 1 ]]; then
    # The C compiler and ABI can be selected independently of the linker.
    env -u ESKIU_ROOT -u LD_LIBRARY_PATH ESKIUC_CANDIDATE="$pkg/bin/eskiuc" \
        ESKIU_C_COMPILER="${ESKIU_C_COMPILER:-clang-22}" CLANG="$work/no-clang" CC=gcc \
        tests/selfhost/corpus_parity.sh
fi
