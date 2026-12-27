#!/usr/bin/env bash
# Native MSYS2 MINGW64 build. Keep the seed out of the ZIP.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ $MSYSTEM == MINGW64 && $(uname -m) == x86_64 ]]
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
archive=build/eskiuc-candidate-windows-x86_64.zip
dll=("$MINGW_PREFIX"/bin/libLLVM*.dll)
[[ ${#dll[@]} == 1 && -f ${dll[0]} ]]
export CC=gcc CLANG=missing-clang ESKIU_ROOT="$(cygpath -m "$PWD")"
gcc -Wall -Wextra -Werror -O2 -c selfhost/windows_host.c -o "$work/host.o"
prev=build/eskiuc.exe
for n in 1 2 3; do
    "$prev" -c selfhost/esk_main_llvm.esk -o "$work/$n.o"
    gcc "$work/$n.o" "$work/host.o" "${dll[0]}" -lpthread -lntdll -o "$work/$n.exe"
    prev="$work/$n.exe"
done
cmp "$work/2.o" "$work/3.o"
python packaging/selfhost-windows.py "$prev" "$MINGW_PREFIX" "$archive"
(cd build && sha256sum -c "$(basename "$archive").sha256")
python -m zipfile -e "$archive" "$work/installed package"
cp tests/{for_initializers,atomic_publication,error_exit_order}.{esk,expected} "$work/"
unset ESKIU_ROOT
if [[ -n ${ESKIU_WIN_RT:-} ]]; then
    ESKIUC_LLVM_C="$(cygpath -m "$work/installed package/bin/eskiuc.exe")" \
        ESKIU_WIN_RT="$(cygpath -m "$ESKIU_WIN_RT")" python tests/selfhost/windows_sanitizers.py
fi
cd "$work"
exe='./installed package/bin/eskiuc.exe'
PATH=/usr/bin "$exe" --version
PATH=/usr/bin "$exe" -c --asan for_initializers.esk -o asan.o
llvm-nm -u asan.o >imports
grep -q '__asan_init' imports
"$exe" --backend=eir -O2 for_initializers.esk -o eir.exe
./eir.exe >out
diff --strip-trailing-cr -u for_initializers.expected out
for name in for_initializers atomic_publication error_exit_order; do
    "$exe" run "$name.esk" >out
    diff --strip-trailing-cr -u "$name.expected" out
    "$exe" -O2 --ubsan "$name.esk" -o "test program.exe"
    "./test program.exe" >out
    diff --strip-trailing-cr -u "$name.expected" out
done
if "$exe" --diagnostics=json missing.esk 2>err; then exit 1; fi
grep -F '"id":"could-not-open-file"' err
"$exe" --complete-at=10:6 for_initializers.esk >complete
grep -F $'variable\ttotal\tint' complete
"$exe" --diagnostics=json --symbols for_initializers.esk >symbols
grep -F $'function\tmain' symbols
