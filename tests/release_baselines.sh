#!/usr/bin/env bash
# Use the same pinned release archives for the seed and installed candidates.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for version in 0.17.1 0.18.0; do
  case "$version" in
    0.17.1) digest=31f2353556fbdfb91cb348602cc2a8522c81e07ff9de553129dd601ae81fa7e1 ;;
    0.18.0) digest=e93db09be75d246328ab301cfea167a92bc90c60e74bf9fcc41bb135cc4bea39 ;;
  esac
  base="$work/$version"
  mkdir "$base"
  curl -fsSL --retry 3 "https://github.com/eskiu-lang/eskiu/releases/download/v$version/eskiuc-linux-x86_64.tar.gz" -o "$base/release.tgz"
  echo "$digest  $base/release.tgz" | sha256sum -c -
  if [[ -n ${ESKIU_KEEP_BASELINES:-} ]]; then
    mkdir -p "$ESKIU_KEEP_BASELINES"
    cp "$base/release.tgz" "$ESKIU_KEEP_BASELINES/$version.tgz"
  fi
  tar -xzf "$base/release.tgz" -C "$base"
  tests/release_compat.sh "$version" "$base/bin/eskiuc"
done
