#!/bin/sh
# Eskiu installer.
#
#   curl -fsSL https://eskiu-lang.org/install.sh | sh
#   curl -fsSL https://eskiu-lang.org/install.sh | sh -s -- --with-ui   # also the ui tool
#
# Downloads the prebuilt eskiuc for your platform from GitHub Releases, verifies its
# checksum, and installs it under a prefix. Linking native programs needs a C toolchain.
#
# Environment overrides:
#   ESKIU_ARCHIVE   trusted local tarball with adjacent .sha256 (offline, compiler only)
#   ESKIU_ROLLBACK  1 restores the last compiler installation (--rollback)
#   ESKIU_RECOVER   1 finishes recovery and exits without downloading (--recover)
#   ESKIU_VERSION   release tag to install (default: latest), e.g. v0.8.0
#   ESKIU_PREFIX    install prefix (default: /usr/local if writable, else ~/.eskiu)
#   ESKIU_WITH_UI   1 also installs the ui tool (eskiu-packages/ui), as --with-ui does
#   UI_VERSION      ui release tag to install (default: latest)
#
set -eu

REPO="eskiu-lang/eskiu"
VERSION="${ESKIU_VERSION:-latest}"
UI_REPO="eskiu-packages/ui"
UI_VERSION="${UI_VERSION:-latest}"
WITH_UI="${ESKIU_WITH_UI:-0}"
for a in "$@"; do
  case "$a" in
    --rollback) ESKIU_ROLLBACK=1 ;;
    --recover) ESKIU_RECOVER=1 ;;
    --with-ui) WITH_UI=1 ;;
    *) printf 'unknown option: %s\n' "$a" >&2; exit 2 ;;
  esac
done

say()  { printf '%s\n' "$*"; }
info() { printf '\033[1m%s\033[0m\n' "$*" >&2; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*" >&2; }
err()  { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

os="$(uname -s)"
arch="$(uname -m)"
case "$os" in
  Darwin)
    case "$arch" in
      arm64|aarch64) plat="macos-arm64" ;;
      x86_64) plat="macos-x86_64" ;;
      *) err "No prebuilt macOS binary for $arch (arm64/x86_64 only). Build from source: https://github.com/$REPO" ;;
    esac ;;
  Linux)
    case "$arch" in
      x86_64|amd64) plat="linux-x86_64" ;;
      arm64|aarch64) plat="linux-arm64" ;;
      *) err "No prebuilt Linux binary for $arch (x86_64/arm64 only). Build from source: https://github.com/$REPO" ;;
    esac ;;
  *)
    err "Unsupported OS: $os. On Windows, use install.ps1 (https://eskiu-lang.org/install.ps1) or the .zip from https://github.com/$REPO/releases." ;;
esac

asset="eskiuc-$plat.tar.gz"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# fetch REPO VERSION ASSET: downloads a release asset into $tmp and checks it against the
# release's SHA256SUMS (best effort: warns and goes on when the release has none).
fetch() {
  if [ "$2" = "latest" ]; then
    url="https://github.com/$1/releases/latest/download"
  else
    url="https://github.com/$1/releases/download/$2"
  fi
  info "Downloading $3 ($2) ..."
  curl -fSL --proto '=https' --tlsv1.2 -o "$tmp/$3" "$url/$3" || err "Download failed: $url/$3"
  rm -f "$tmp/SHA256SUMS"
  if curl -fsSL --proto '=https' -o "$tmp/SHA256SUMS" "$url/SHA256SUMS" 2>/dev/null; then
    line="$(grep " $3\$" "$tmp/SHA256SUMS" 2>/dev/null || true)"
    if [ -n "$line" ]; then
      info "Verifying checksum ..."
      expected="$(printf '%s' "$line" | awk '{print $1}')"
      if command -v sha256sum >/dev/null 2>&1; then
        actual="$(sha256sum "$tmp/$3" | awk '{print $1}')"
      else
        actual="$(shasum -a 256 "$tmp/$3" | awk '{print $1}')"
      fi
      [ "$expected" = "$actual" ] || err "Checksum mismatch for $3 (expected $expected, got $actual)."
    else
      warn "No checksum entry for $3 in SHA256SUMS; skipping verification."
    fi
  else
    warn "No SHA256SUMS published for $1 $2; skipping checksum verification."
  fi
}

# Choose an install prefix: /usr/local if we can write it, else a per-user dir.
if [ -n "${ESKIU_PREFIX:-}" ]; then
  prefix="$ESKIU_PREFIX"
elif [ "$(id -u)" = "0" ] || [ -w /usr/local ]; then
  prefix="/usr/local"
else
  prefix="$HOME/.eskiu"
fi

# One writer per prefix. Keep the journal on the destination filesystem.
mkdir -p "$prefix"
prefix=$(cd "$prefix" && pwd -P)
state="$prefix/.eskiu-installer"
[ ! -L "$state" ] || err "Unsafe installer directory."
mkdir -p -m 700 "$state"
pending="$state/pending"
previous="$state/previous"
manifest="$state/manifest"
for entry in pending previous build discard retired manifest replacement writer; do
  [ ! -L "$state/$entry" ] || err "Unsafe installer state: $entry"
done
lock="$state/lock"
cleanup() {
  if [ "$(readlink "$lock" 2>/dev/null || true)" = "$$" ]; then rm -f "$lock"; fi
  rm -rf "$tmp"
}
if command -v flock >/dev/null 2>&1; then
  exec 9>>"$state/writer"
  flock -n 9 || err "Another installation is running."
elif ! ln -s "$$" "$lock" 2>/dev/null; then
  # macOS ships without flock. Reclaim a PID lock after an abrupt exit.
  owner=$(readlink "$lock") || err "Invalid installer lock."
  case "$owner" in ''|*[!0-9]*) err "Invalid installer lock." ;; esac
  if kill -0 "$owner" 2>/dev/null; then err "Another installation is running."; fi
  rm "$lock"
  ln -s "$$" "$lock" || err "Cannot acquire installer lock."
fi
trap cleanup EXIT
trap 'exit 1' INT TERM HUP

# Package names are relative, single-line paths. Never follow a link in the prefix.
check_path() {
  case "$1" in
    *[!a-zA-Z0-9_./+@-]*|*/../*|*/./*|*//*|*/..|*/.|*/|bin/ui) err "Unsafe package path: $1" ;;
    bin/*|lib/*|share/*) ;;
    *) err "Unknown package path: $1" ;;
  esac
  part=$1
  while :; do
    [ ! -L "$prefix/$part" ] || err "Refusing symbolic link: $part"
    case "$part" in */*) part=${part%/*} ;; *) break ;; esac
  done
  [ ! -e "$prefix/$1" ] || [ -f "$prefix/$1" ] || err "Expected file: $1"
}
digest() {
  if [ ! -f "$1" ]; then echo '-'; return; fi
  if command -v sha256sum >/dev/null 2>&1; then
    sum=$(sha256sum <"$1") || exit 1
  else
    sum=$(shasum -a 256 <"$1") || exit 1
  fi
  printf '%s\n' "${sum%% *}"
}
replace_file() {
  mkdir -p "${2%/*}"
  cp -p "$1" "$state/replacement"
  mv -f "$state/replacement" "$2"
}
# First validate the entire journal, including backups. A repeated restore
# accepts both sides of every change, so recovery itself can be interrupted.
validate_restore() {
  while read -r before after path; do
    check_path "$path"
    actual=$(digest "$prefix/$path")
    if [ "$actual" != "$after" ]; then
      [ "$2" = recover ] && [ "$actual" = "$before" ] || err "Local change blocks restore: $path"
    fi
    if [ "$before" != - ]; then
      [ "$(digest "$1/files/$path")" = "$before" ] || err "Invalid backup: $path"
    fi
  done < "$1/plan"
}
recover() {
  if [ -d "$pending" ]; then
    info "Restoring interrupted installation ..."
    validate_restore "$pending" recover
    while read -r before after path; do
      [ "$(digest "$prefix/$path")" != "$before" ] || continue
      if [ "$before" = - ]; then
        rm -f "$prefix/$path"
      else
        replace_file "$pending/files/$path" "$prefix/$path"
      fi
    done < "$pending/plan"
    replace_file "$pending/old" "$manifest"
    mv "$pending" "$state/discard"
  fi
  if [ -d "$state/retired" ] && [ ! -d "$previous" ]; then
    mv "$state/retired" "$previous"
  fi
  rm -rf "$state/discard" "$state/retired" "$state/build"
  rm -f "$state/replacement"
}
recover
if [ "${ESKIU_ROLLBACK:-0}" = 1 ]; then
  [ -f "$previous/had-compiler" ] || err "No previous installation."
  validate_restore "$previous" rollback
  mv "$previous" "$pending"
  recover
  "$prefix/bin/eskiuc" --version
  exit 0
fi
[ "${ESKIU_RECOVER:-0}" != 1 ] || exit 0
if [ -n "${ESKIU_ARCHIVE:-}" ]; then
  [ "$WITH_UI" != 1 ] || err "Offline installation supports the compiler only."
else
  command -v curl >/dev/null 2>&1 || err "curl is required."
fi
command -v tar  >/dev/null 2>&1 || err "tar is required."

if [ -n "${ESKIU_ARCHIVE:-}" ]; then
  cp "$ESKIU_ARCHIVE" "$tmp/$asset" || err "Cannot read local archive."
  if command -v sha256sum >/dev/null 2>&1; then
    actual="$(sha256sum "$tmp/$asset" | awk '{print $1}')"
  else
    actual="$(shasum -a 256 "$tmp/$asset" | awk '{print $1}')"
  fi
  [ "${#actual}" = 64 ] && [ "$(cat "$ESKIU_ARCHIVE.sha256")" = "$actual  ${ESKIU_ARCHIVE##*/}" ] ||
    err "Missing or invalid local archive checksum."
else
  fetch "$REPO" "$VERSION" "$asset"
fi

# Reject incomplete packages and incompatible hosts before touching the prefix.
mkdir "$tmp/check"
tar -xzf "$tmp/$asset" -C "$tmp/check" || err "Invalid compiler archive."
[ -f "$tmp/check/lib/eskiu/stdlib/result.esk" ] || err "Missing standard library."
"$tmp/check/bin/eskiuc" --version >/dev/null || err "Staged compiler cannot run."

info "Installing to $prefix ..."
build="$state/build"
mkdir "$build"
: > "$build/old"
if [ -f "$manifest" ]; then cp "$manifest" "$build/old"; fi
if [ -f "$prefix/bin/eskiuc" ]; then touch "$build/had-compiler"; fi
(cd "$tmp/check" && find . ! -type d -print) > "$tmp/list"
LC_ALL=C sort "$tmp/list" > "$tmp/sorted"
while IFS= read -r entry; do
  path=${entry#./}
  check_path "$path"
  [ -f "$tmp/check/$path" ] && [ ! -L "$tmp/check/$path" ] || err "Invalid archive entry: $path"
  new=$(digest "$tmp/check/$path")
  echo "$new $path"
done < "$tmp/sorted" > "$build/new"
# Include removed paths only when they still match the last installed digest.
awk 'FILENAME==ARGV[1] {seen[$2]=1; print $1, $2, "-"; next}
     !($2 in seen) {print "-", $2, $1}' "$build/new" "$build/old" > "$tmp/changes"
while read -r after path owned; do
  check_path "$path"
  before=$(digest "$prefix/$path")
  [ "$before" != "$after" ] || continue
  if [ "$after" = - ] && [ "$before" != "$owned" ]; then
    warn "Keeping modified file: $path"
    continue
  fi
  if [ "$before" != - ]; then
    mkdir -p "$build/files/${path%/*}"
    cp -p "$prefix/$path" "$build/files/$path"
  fi
  echo "$before $after $path"
done < "$tmp/changes" > "$build/plan"

bin="$prefix/bin/eskiuc"
if [ -s "$build/plan" ] || ! cmp -s "$build/new" "$build/old"; then
  mv "$build" "$pending"
  # Run recovery on ordinary errors too. SIGKILL leaves pending for next time.
  trap 'rc=$?; trap cleanup EXIT; recover; cleanup; exit "$rc"' EXIT
  while read -r before after path; do
    check_path "$path"
    [ "$(digest "$prefix/$path")" = "$before" ] || err "File changed during update: $path"
    if [ "$after" = - ]; then
      rm "$prefix/$path"
    else
      replace_file "$tmp/check/$path" "$prefix/$path"
    fi
  done < "$pending/plan"
  ver=$("$bin" --version) || err "Installed compiler cannot run."
  replace_file "$pending/new" "$manifest"
  if [ -d "$previous" ]; then mv "$previous" "$state/retired"; fi
  mv "$pending" "$previous"
  trap cleanup EXIT
  rm -rf "$state/retired"
else
  rm -rf "$build"
  ver=$("$bin" --version) || err "Installed compiler cannot run."
fi
info "Installed ${ver:-eskiuc} to $bin"

# The ui tool (eskiu-packages/ui): one binary, bin/ui, next to eskiuc.
if [ "$WITH_UI" = "1" ]; then
  fetch "$UI_REPO" "$UI_VERSION" "ui-$plat.tar.gz"
  tar -xzf "$tmp/ui-$plat.tar.gz" -C "$prefix"
  [ -x "$prefix/bin/ui" ] || err "Install failed: $prefix/bin/ui not found after extraction."
  info "Installed ui to $prefix/bin/ui"
fi

# The LLVM candidate uses GCC on Linux and system cc on macOS.
if ! command -v clang >/dev/null 2>&1 && ! command -v cc >/dev/null 2>&1; then
  warn "A C toolchain is required to link native output:"
  case "$os" in
    Darwin) warn "  xcode-select --install" ;;
    Linux)  warn "  sudo apt install build-essential" ;;
  esac
fi

# PATH guidance (only if the bin dir is not already on PATH).
case ":${PATH}:" in
  *":$prefix/bin:"*) : ;;
  *)
    say ""
    say "Add eskiuc to your PATH (append to your shell profile):"
    say "  export PATH=\"$prefix/bin:\$PATH\""
    ;;
esac

say ""
say "Done. Try:  eskiuc --version"
if [ "$WITH_UI" = "1" ]; then say "      and:  ui new myapp && cd myapp && ui serve"; fi
