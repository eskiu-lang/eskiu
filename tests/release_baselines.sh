#!/usr/bin/env bash
# Use the same pinned release archives for the seed and installed candidates.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) host=linux-x86_64 ;;
  Linux-aarch64) host=linux-arm64 ;;
  Darwin-arm64) host=macos-arm64 ;;
  Darwin-x86_64) host=macos-x86_64 ;;
  *) echo "No release baseline for $(uname -sm)" >&2; exit 2 ;;
esac
sha256() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }
for version in 0.17.1 0.18.0; do
  case "$version-$host" in
    0.17.1-linux-x86_64) digest=31f2353556fbdfb91cb348602cc2a8522c81e07ff9de553129dd601ae81fa7e1 ;;
    0.17.1-linux-arm64) digest=6b99168444b54dde958b279329f4ab26af89c61ca2e53299d5140d04dc5aff5f ;;
    0.17.1-macos-arm64) digest=536045c74574e29957f2b4badafd5cf8022eb283e561dc0652cecbdacd9368d1 ;;
    0.17.1-macos-x86_64) digest=8c0639e9dd6e9dcc07bd09851ef6095cfcb5a7d8d38384320a5aca4207826af7 ;;
    0.18.0-linux-x86_64) digest=e93db09be75d246328ab301cfea167a92bc90c60e74bf9fcc41bb135cc4bea39 ;;
    0.18.0-linux-arm64) digest=9e1c6b96256e00e58d6172e9d1d01b5700e475c54ee8090c1be0cbd264c202d8 ;;
    0.18.0-macos-arm64) digest=fa4e9169f66560fd422db2c3784e9d8e5ab8e1d43065b47c3eb20368f4ab862a ;;
    0.18.0-macos-x86_64) digest=ce1f6475f424ca1d8834c5c94928a6db58f90396b1cee9ace1087f8d6ed3d666 ;;
  esac
  base="$work/$version"
  mkdir "$base"
  curl -fsSL --retry 3 "https://github.com/eskiu-lang/eskiu/releases/download/v$version/eskiuc-$host.tar.gz" -o "$base/release.tgz"
  echo "$digest  $base/release.tgz" | sha256 -c -
  if [[ -n ${ESKIU_KEEP_BASELINES:-} ]]; then
    mkdir -p "$ESKIU_KEEP_BASELINES"
    cp "$base/release.tgz" "$ESKIU_KEEP_BASELINES/$version.tgz"
  fi
  tar -xzf "$base/release.tgz" -C "$base"
  tests/release_compat.sh "$version" "$base/bin/eskiuc"
done
