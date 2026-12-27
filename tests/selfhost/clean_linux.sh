#!/usr/bin/env bash
# Run the real Unix installer with no network, checkout, user files or build tree.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
candidate=$(realpath "${1:?usage: clean_linux.sh CANDIDATE [OLD_ARCHIVE ...]}")
shift
mounts=()
args=()
for old in "$@"; do
    dst="/archives/release-${#args[@]}.tgz"
    mounts+=(--ro-bind "$(realpath "$old")" "$dst")
    args+=("$dst")
done
for file in site/install.sh tests/selfhost/upgrade.sh tests/error_exit_order.esk tests/error_exit_order.expected; do
    mounts+=(--ro-bind "$root/$file" "/test/$file")
done
archive="/archives/$(basename "$candidate")"
exec bwrap --unshare-all --die-with-parent --new-session --clearenv \
    --ro-bind /usr/bin /usr/bin --ro-bind /usr/lib /usr/lib --ro-bind-try /usr/lib64 /usr/lib64 \
    --ro-bind-try /etc/alternatives /etc/alternatives --ro-bind-try /usr/libexec /usr/libexec --symlink usr/bin /bin --symlink usr/lib /lib \
    --symlink usr/lib64 /lib64 --dev /dev --proc /proc --tmpfs /tmp \
    --setenv PATH /usr/bin:/bin --setenv LC_ALL C \
    --ro-bind "$candidate" "$archive" --ro-bind "$candidate.sha256" "$archive.sha256" \
    "${mounts[@]}" --chdir /tmp -- /bin/bash /test/tests/selfhost/upgrade.sh "$archive" "${args[@]}"
