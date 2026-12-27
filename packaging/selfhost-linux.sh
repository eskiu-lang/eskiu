#!/usr/bin/env bash
# Assemble the experimental Linux package from the locally built LLVM driver.
set -euo pipefail
umask 022
cd "$(dirname "$0")/.."
driver=${ESKIUC_LLVM_C:-build/eskiuc-esk-llvm}
archive=${1:-build/eskiuc-selfhost-linux-$(uname -m).tar.gz}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/lib/eskiu" "$work/share/licenses"
install -m755 "$driver" "$work/bin/eskiuc"
cp -R stdlib "$work/lib/eskiu/"
chmod -R a+rX "$work/lib/eskiu/stdlib"
cp LICENSE "$work/share/licenses/Eskiu"
# Match the real SONAME, which can differ from the development symlink.
deps=$(LC_ALL=C ldd "$driver")
lib=$(awk '/libLLVM[^ ]* => / {print $3}' <<<"$deps")
name=$(awk '/libLLVM[^ ]* => / {print $1}' <<<"$deps")
[[ "$name" == libLLVM* && "$name" != */* && -f "$lib" ]] || {
    echo "Cannot resolve shared LLVM for $driver" >&2
    exit 1
}
install -m644 "$lib" "$work/lib/eskiu/$name"
cp "${LLVM_COPYRIGHT:-/usr/share/doc/libllvm22/copyright}" "$work/share/licenses/LLVM"
cp /usr/share/common-licenses/Apache-2.0 "$work/share/licenses/"
# Require the archive's own LLVM, even if the host has a compatible installation.
resolved=$(env -u LD_LIBRARY_PATH ldd "$work/bin/eskiuc" | awk '/libLLVM[^ ]* => / {print $3}')
[[ "$resolved" -ef "$work/lib/eskiu/$name" ]] || {
    echo 'The packaged compiler does not resolve the bundled LLVM' >&2
    exit 1
}
mkdir -p "$(dirname "$archive")"
# Normalize ownership, permissions, timestamps and traversal order.
tar --sort=name --mtime="@${SOURCE_DATE_EPOCH:-0}" --owner=0 --group=0 --numeric-owner \
    --mode=u+rwX,go+rX,go-w -C "$work" -cf - bin lib share | gzip -n > "$archive"
(cd "$(dirname "$archive")" && sha256sum "$(basename "$archive")") > "$archive.sha256"
echo "$archive"
