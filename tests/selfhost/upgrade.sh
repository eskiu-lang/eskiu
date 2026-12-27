#!/usr/bin/env bash
# Offline Unix install, upgrade, failed upgrade and reinstall. All paths are disposable.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
candidate=${1:?usage: upgrade.sh CANDIDATE [OLD_ARCHIVE ...]}
shift
# The installer resolves its prefix; on macOS the temporary directory is behind a link.
work=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work"' EXIT
export HOME="$work/new home" TMPDIR="$work/temp" ESKIU_PREFIX="$work/new home/Eskiu SDK"
unset ESKIU_ROOT ESKIU_WITH_UI ESKIU_VERSION ESKIU_TARGET_CC LD_LIBRARY_PATH DYLD_LIBRARY_PATH ESKIU_ROLLBACK ESKIU_RECOVER
mkdir -p "$HOME" "$TMPDIR" "$work/project" "$work/packages"
cp "$root/tests/error_exit_order."{esk,expected} "$work/project/"
if [[ $(uname -s) == Darwin ]]; then
    hash() { shasum -a 256 "$1" | awk '{print $1}'; }
    export CC=/usr/bin/cc
else
    hash() { sha256sum "$1" | awk '{print $1}'; }
    export CC=gcc
fi
export CLANG="$work/missing"
install_archive() {
    ESKIU_ARCHIVE="$1" sh "$root/site/install.sh" >"$work/install.log" 2>&1 || {
        cat "$work/install.log" >&2
        return 1
    }
}
check_program() (
    cd "$work/project"
    "$ESKIU_PREFIX/bin/eskiuc" --version
    "$ESKIU_PREFIX/bin/eskiuc" error_exit_order.esk -o "test program"
    "./test program" >actual
    diff -u error_exit_order.expected actual
)
check_candidate() {
    cmp "$work/reference/bin/eskiuc" "$ESKIU_PREFIX/bin/eskiuc"
    check_program
}
mkdir "$work/reference"
# Only unpack the reference after checking the artifact's digest.
[[ "$(cat "$candidate.sha256")" == "$(hash "$candidate")  ${candidate##*/}" ]]
tar -xzf "$candidate" -C "$work/reference"
install_archive "$candidate"
check_candidate
echo "ok  fresh install"
for previous in "$@"; do
    # The official Linux x86-64 (pinned by release_baselines.sh) and macOS arm64 archives.
    digest=$(hash "$previous")
    case "$digest" in
        31f2353556fbdfb91cb348602cc2a8522c81e07ff9de553129dd601ae81fa7e1|\
        536045c74574e29957f2b4badafd5cf8022eb283e561dc0652cecbdacd9368d1) version=0.17.1 ;;
        e93db09be75d246328ab301cfea167a92bc90c60e74bf9fcc41bb135cc4bea39|\
        fa4e9169f66560fd422db2c3784e9d8e5ab8e1d43065b47c3eb20368f4ab862a) version=0.18.0 ;;
        *) echo "Unrecognized release archive" >&2; exit 1 ;;
    esac
    export ESKIU_PREFIX="$HOME/upgrade from $version"
    cp "$previous" "$work/packages/old.tar.gz"
    printf '%s  old.tar.gz\n' "$digest" >"$work/packages/old.tar.gz.sha256"
    install_archive "$work/packages/old.tar.gz"
    [[ $("$ESKIU_PREFIX/bin/eskiuc" --version) == "Eskiu $version "* ]]
    check_program
    printf 'preserved UI\n' >"$ESKIU_PREFIX/bin/ui"
    old=$(hash "$ESKIU_PREFIX/bin/eskiuc")
    head -c 512 "$candidate" >"$work/packages/bad.tar.gz"
    printf '%s  bad.tar.gz\n' "$(hash "$candidate")" >"$work/packages/bad.tar.gz.sha256"
    if install_archive "$work/packages/bad.tar.gz" 2>"$work/error"; then exit 1; fi
    grep -q 'invalid local archive checksum' "$work/error"
    [[ $(hash "$ESKIU_PREFIX/bin/eskiuc") == "$old" ]]
    check_program
    install_archive "$candidate"
    check_candidate
    [[ $(cat "$ESKIU_PREFIX/bin/ui") == 'preserved UI' ]]
    sh "$root/site/install.sh" --rollback
    [[ $(hash "$ESKIU_PREFIX/bin/eskiuc") == "$old" ]]
    check_program
    install_archive "$candidate"
    check_candidate
    echo "ok  $version upgrade and preservation"
done
# Also exercise failure paths on platforms without a historical artifact.
printf 'unrelated\n' >"$ESKIU_PREFIX/bin/unrelated"
mkdir "$work/empty"
tar -czf "$work/packages/empty.tar.gz" -C "$work/empty" .
printf '%s  empty.tar.gz\n' "$(hash "$work/packages/empty.tar.gz")" >"$work/packages/empty.tar.gz.sha256"
if install_archive "$work/packages/empty.tar.gz" 2>"$work/error"; then exit 1; fi
grep -q 'Missing standard library' "$work/error"
check_candidate
install_archive "$candidate"
check_candidate
[[ $(cat "$ESKIU_PREFIX/bin/unrelated") == unrelated ]]
echo "ok  incomplete package rejected, existing install runnable, reinstall passed"

# Small packages let us kill the actual installer midway through replacing files.
export ESKIU_PREFIX="$HOME/fault tests"
fixture() {
    local tree="$work/$1" package="$work/$1.tar.gz"
    mkdir -p "$tree/bin" "$tree/lib/eskiu/stdlib"
    printf '#!/bin/sh\necho "Eskiu %s"\n' "$1" >"$tree/bin/eskiuc"
    chmod +x "$tree/bin/eskiuc"
    echo "$1" >"$tree/lib/eskiu/stdlib/result.esk"
    if [[ $1 == old ]]; then
        echo obsolete >"$tree/lib/obsolete"
        echo original >"$tree/lib/custom"
    else
        echo added >"$tree/lib/added"
    fi
    tar -czf "$package" -C "$tree" bin lib
    printf '%s  %s.tar.gz\n' "$(hash "$package")" "$1" >"$package.sha256"
}
fixture old
fixture new
install_archive "$work/old.tar.gz"
echo local >"$ESKIU_PREFIX/lib/custom"
mkdir "$work/shim"
export REAL_MV="$(command -v mv)"
cat >"$work/shim/mv" <<'SH'
#!/bin/sh
"$REAL_MV" "$@" || exit 1
if [ "$3" = "$ESKIU_PREFIX/bin/eskiuc" ] && [ ! -f "$HOME/injected" ]; then
    touch "$HOME/injected"
    if [ "$FAULT" = kill ]; then kill -9 "$PPID"; fi
    exit 79
fi
SH
chmod +x "$work/shim/mv"
assert_old() {
    [[ $("$ESKIU_PREFIX/bin/eskiuc" --version) == 'Eskiu old' ]]
    [[ $(cat "$ESKIU_PREFIX/lib/eskiu/stdlib/result.esk") == old ]]
    [[ $(cat "$ESKIU_PREFIX/lib/obsolete") == obsolete ]]
    [[ $(cat "$ESKIU_PREFIX/lib/custom") == local && ! -e "$ESKIU_PREFIX/lib/added" ]]
}
for fault in error kill; do
    rm -f "$HOME/injected"
    if PATH="$work/shim:$PATH" FAULT=$fault install_archive "$work/new.tar.gz" 2>"$work/error"; then exit 1; fi
    [[ -f "$HOME/injected" ]]
    if [[ $fault == kill ]]; then
        [[ $("$ESKIU_PREFIX/bin/eskiuc" --version) == 'Eskiu new' ]]
        # Automatic recovery must precede validation of the next package.
        if install_archive "$work/packages/empty.tar.gz" 2>"$work/error"; then exit 1; fi
        grep -q 'Missing standard library' "$work/error"
    fi
    assert_old
done
install_archive "$work/new.tar.gz"
install_archive "$work/new.tar.gz"
[[ ! -e "$ESKIU_PREFIX/lib/obsolete" && $(cat "$ESKIU_PREFIX/lib/custom") == local ]]
echo user >"$ESKIU_PREFIX/lib/added"
if sh "$root/site/install.sh" --rollback 2>"$work/error"; then exit 1; fi
grep -q 'Local change blocks restore' "$work/error"
[[ $(cat "$ESKIU_PREFIX/lib/added") == user ]]
echo added >"$ESKIU_PREFIX/lib/added"
rm -f "$HOME/injected"
if PATH="$work/shim:$PATH" FAULT=kill sh "$root/site/install.sh" --rollback 2>"$work/error"; then exit 1; fi
[[ -f "$HOME/injected" && -f "$ESKIU_PREFIX/lib/added" ]]
sh "$root/site/install.sh" --recover
sh "$root/site/install.sh" --recover
assert_old
if sh "$root/site/install.sh" --rollback 2>"$work/error"; then exit 1; fi
grep -q 'No previous installation' "$work/error"
mv "$ESKIU_PREFIX/lib" "$work/external"
ln -s "$work/external" "$ESKIU_PREFIX/lib"
if install_archive "$work/new.tar.gz" 2>"$work/error"; then exit 1; fi
grep -q 'Refusing symbolic link' "$work/error"
assert_old
echo 'ok  write failure, SIGKILL recovery, obsolete files, local edits, interrupted rollback and link refusal'
