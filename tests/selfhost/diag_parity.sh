#!/usr/bin/env bash
# Parity gate for `--diagnostics=json` (docs/dev/diagnostics.md).
#
#   * Byte-exact: the self-hosted driver (selfhost/esk_main.esk) prints the same JSON
#     lines as eskiuc for every file of tests/errors/, tests/warnings/ (with no flags,
#     -Wall -Wextra and -Werror -Wall) and tests/diag/ (its DIAG-FLAGS), through
#     --test-typechecker. No per-file exceptions.
#   * Same set: eskiuc's JSON has one error or warning object per error or warning line
#     of its text form.
#   * Ids: the ids eskiuc gives over this corpus are the list in
#     docs/dev/diagnostic-ids.txt (UPDATE=1 rewrites it).
#
# Green (exit 0) = all three hold.

set -u
cd "$(dirname "$0")/../.." || exit 2

BIN="${ESKIUC:-}"
if [ -z "$BIN" ]; then
    if [ -x build/eskiuc ]; then BIN=build/eskiuc
    elif command -v eskiuc >/dev/null 2>&1; then BIN=eskiuc
    else echo "diag_parity: cannot find eskiuc (set ESKIUC or build it)"; exit 2; fi
fi


work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
DRV="${ESKIUC_CANDIDATE:-}"
if [ -z "$DRV" ]; then
    DRV="$work/esk_main"
    if ! "$BIN" selfhost/esk_main.esk -o "$DRV" >/dev/null 2>"$work/build.log"; then
        echo "diag_parity: failed to build selfhost/esk_main.esk"; cat "$work/build.log"; exit 2
    fi
fi

fail=0
same=0
: > "$work/ids"

check() {   # check FILE FLAGS...
    local f="$1"; shift
    local ref got rc gc text n_text n_json
    ref="$("$BIN" --diagnostics=json --test-typechecker "$@" "$f" 2>&1 >/dev/null)"; rc=$?
    got="$(ESKIU_ROOT="$(pwd)" "$DRV" --diagnostics=json --test-typechecker "$@" "$f" 2>&1 >/dev/null)"; gc=$?
    printf '%s\n' "$ref" | sed -n -E 's/^\{"severity":"[a-z]+","id":"([^"]*)".*/\1/p' >> "$work/ids"
    text="$("$BIN" --test-typechecker "$@" "$f" 2>&1 >/dev/null)"
    n_text="$(printf '%s\n' "$text" | grep -cE '^(error|warning): |^[^ ]*:[0-9]+:[0-9]+: (error|warning): ')"
    n_json="$(printf '%s\n' "$ref" | grep -cE '^\{"severity":"(error|warning)"')"
    if [ "$n_text" != "$n_json" ]; then
        echo "  FAIL  $f $*  ($n_text diagnostics in the text form, $n_json JSON objects)"; fail=1
    fi
    if [ "$rc" -eq "$gc" ] && [ "$rc" -le 1 ] && [ "$ref" = "$got" ]; then
        same=$((same + 1))
    else
        echo "  FAIL  $f $*"
        diff <(printf '%s\n' "$ref") <(printf '%s\n' "$got") | sed 's/^/    /' | head -10
        fail=1
    fi
}

echo "JSON diagnostics (byte-exact):"
for f in tests/errors/*.esk; do
    check "$f"
done
for f in tests/warnings/*.esk; do
    check "$f"
    check "$f" -Wall -Wextra
    check "$f" -Werror -Wall
done
for f in tests/diag/*.esk; do
    flags="$(head -1 "$f" | sed -n 's|^// DIAG-FLAGS:[[:space:]]*||p')"
    # shellcheck disable=SC2086
    check "$f" $flags
done
echo "  ok: $same runs agree"

echo "Diagnostic ids (docs/dev/diagnostic-ids.txt):"
LIST=docs/dev/diagnostic-ids.txt
sort -u "$work/ids" > "$work/ids.sorted"
if [ "${UPDATE:-0}" = 1 ]; then
    {
        echo "# The diagnostic ids the test corpus produces (tests/selfhost/diag_parity.sh;"
        echo "# UPDATE=1 tests/selfhost/diag_parity.sh rewrites this file). How an id is"
        echo "# made from its message: docs/dev/diagnostics.md."
        cat "$work/ids.sorted"
    } > "$LIST"
    echo "  wrote $LIST ($(wc -l < "$work/ids.sorted" | tr -d ' ') ids)"
elif ! diff <(grep -v '^#' "$LIST") "$work/ids.sorted" > "$work/ids.diff"; then
    echo "  FAIL  the corpus ids differ from $LIST (UPDATE=1 rewrites it):"
    sed 's/^/    /' "$work/ids.diff" | head -20
    fail=1
else
    echo "  ok: $(wc -l < "$work/ids.sorted" | tr -d ' ') ids"
fi

echo "----"
if [ "$fail" -eq 0 ]; then echo "diag parity: OK"; else echo "diag parity: MISMATCH"; fi
exit "$fail"
