#!/usr/bin/env bash
# Build the macOS candidate from the experimental driver. No publication.
set -euo pipefail
cd "$(dirname "$0")/.."
driver=${ESKIUC_LLVM_C:-build/eskiuc-esk-llvm}
archive=${1:-build/eskiuc-selfhost-macos-$(uname -m).tar.gz}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
prefix="$work/stage"
mkdir -p "$prefix/bin" "$prefix/lib/eskiu" "$prefix/share/licenses"
llvm=$(brew --prefix llvm@22)
export ESKIU_ROOT="$PWD" DYLD_LIBRARY_PATH="$llvm/lib" CLANG="$work/no-clang" CC=/usr/bin/cc
"$driver" -O2 selfhost/esk_main_llvm.esk --link-arg "$llvm/lib/libLLVM.dylib" \
    --link-arg "-Wl,-rpath,$llvm/lib" -o "$prefix/bin/eskiuc"
cp -R stdlib "$prefix/lib/eskiu/"
cp LICENSE "$prefix/share/licenses/Eskiu"
cp "${LLVM_COPYRIGHT:-$llvm/LICENSE.TXT}" "$prefix/share/licenses/LLVM"
unset ESKIU_ROOT DYLD_LIBRARY_PATH
(
    cd "$prefix"
    dylibbundler -cd -of -b -x bin/eskiuc -d lib/deps -p '@executable_path/../lib/deps/' -s "$llvm/lib"
    # Some versions of dylibbundler have already replaced it.
    if otool -l bin/eskiuc | grep -Fq "path $llvm/lib "; then
        install_name_tool -delete_rpath "$llvm/lib" bin/eskiuc
    fi
    # Finish all install-name edits before signing, from dependencies out.
    for dep in lib/deps/*; do
        [[ -L "$dep" ]] || codesign --force --sign - "$dep"
    done
    codesign --force --sign - bin/eskiuc
    for exe in bin/eskiuc lib/deps/*; do
        otool -L "$exe" >"$work/deps"
        if grep -F "$(brew --prefix)/" "$work/deps"; then
            echo "Unbundled dependency in $exe" >&2
            exit 1
        fi
    done
)
mkdir -p "$(dirname "$archive")" "$work/relocated package"
tar -C "$prefix" -czf "$archive" bin lib share
(cd "$(dirname "$archive")" && shasum -a 256 "$(basename "$archive")") >"$archive.sha256"
(cd "$(dirname "$archive")" && shasum -a 256 -c "$(basename "$archive").sha256")
tar -C "$work/relocated package" -xzf "$archive"
installed="$work/relocated package"
for binary in "$installed"/lib/deps/* "$installed/bin/eskiuc"; do
    codesign --verify --strict "$binary"
    lipo "$binary" -verify_arch "$(uname -m)"
done
ESKIUC_LLVM_C="$installed/bin/eskiuc" python3 tests/selfhost/llvm_sanitizers.py
cp tests/{for_initializers,atomic_publication,error_exit_order}.{esk,expected} "$work/"
(
    cd "$work"
    for name in for_initializers atomic_publication error_exit_order; do
        env -i PATH=/usr/bin:/bin HOME="$PWD" CC=/usr/bin/cc CLANG=/missing \
            "./relocated package/bin/eskiuc" run "$name.esk" >out
        diff -u "$name.expected" out
        env -i PATH=/usr/bin:/bin HOME="$PWD" CC=/usr/bin/cc CLANG=/missing \
            "./relocated package/bin/eskiuc" -O2 --ubsan "$name.esk" -o app
        lipo app -verify_arch "$(uname -m)"
        ./app >out
        diff -u "$name.expected" out
    done
)
