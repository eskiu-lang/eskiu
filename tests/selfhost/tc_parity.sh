#!/usr/bin/env bash
# Parity gate for the self-hosted type checker (selfhost/sema.esk) vs the C++ one.
#
# Sema has no byte-exact dump like the lexer/parser; the contract is the VERDICT.
# So, mirroring tests/run.sh's negative tests:
#   * Positive corpus (tests/*.esk): the self-hosted `tc_main` must reach the same
#     verdict as `eskiuc --test-typechecker` (all currently type-check clean → both
#     exit 0). This guards against the checker FALSELY rejecting valid code.
#   * Every negative must be rejected with its EXPECT-ERROR text at the same location.
#
# Green (exit 0) = verdict parity on every positive file + every negative.

set -u
cd "$(dirname "$0")/../.." || exit 2

BIN="${ESKIUC:-}"
if [ -z "$BIN" ]; then
    if [ -x build/eskiuc ]; then BIN=build/eskiuc
    elif command -v eskiuc >/dev/null 2>&1; then BIN=eskiuc
    else echo "tc_parity: cannot find eskiuc (set ESKIUC or build it)"; exit 2; fi
fi


DRIVER=selfhost/esk_main.esk
TCBIN="$(mktemp -t tc_main.XXXXXX)"
trap 'rm -f "$TCBIN"' EXIT
if ! "$BIN" "$DRIVER" -o "$TCBIN" >/dev/null 2>/tmp/tcbuild.$$; then
    echo "tc_parity: failed to build $DRIVER"; cat /tmp/tcbuild.$$; rm -f /tmp/tcbuild.$$; exit 2
fi
rm -f /tmp/tcbuild.$$

fail=0

# ── positives: verdict must match the C++ oracle ──
pos=0
echo "Positive corpus (verdict must match --test-typechecker):"
for f in tests/*.esk; do
    [ -f "$f" ] || continue
    cref=0; "$BIN" --test-typechecker "$f" >/dev/null 2>&1 || cref=1
    cgot=0; ESKIU_ROOT="$(pwd)" "$TCBIN" --test-typechecker "$f" >/dev/null 2>&1 || cgot=1
    if [ "$cref" -eq "$cgot" ]; then
        pos=$((pos + 1))
    else
        echo "  FAIL  ${f#tests/}  (C++ verdict=$cref, self-host=$cgot)"
        fail=1
    fi
done
echo "  ok: $pos/$(ls tests/*.esk | wc -l | tr -d ' ') positive files agree"

echo "Negative corpus:"
for esk in tests/errors/*.esk; do
    [ -e "$esk" ] || continue
    base="$(basename "$esk" .esk)"
    want="$(grep -m1 'EXPECT-ERROR:' "$esk" | sed 's/.*EXPECT-ERROR:[[:space:]]*//')"
    out="$(ESKIU_ROOT="$(pwd)" "$TCBIN" --test-typechecker "$esk" 2>&1)"; code=$?
    if [ "$code" -eq 0 ]; then
        echo "  FAIL  errors/$base  (accepted code that should be rejected)"; fail=1
    elif [ -n "$want" ] && ! printf '%s' "$out" | grep -qF "$want"; then
        echo "  FAIL  errors/$base  (rejected, but message missing \"$want\")"; fail=1
    else
        # Same location as the C++ checker: the line:col of the first error that
        # carries the expected text (a leading `L:C: ` in the text is not matched), or
        # of the first error when the text is on a separate note line.
        wm="$(printf '%s' "$want" | sed -E 's/^[0-9]+:[0-9]+: //')"
        loc() {
            local o l; o="$(cat)"
            l="$(printf '%s\n' "$o" | grep -F -- "$wm" | grep -m1 '^error:')"
            [ -n "$l" ] || l="$(printf '%s\n' "$o" | grep -m1 '^error:')"
            printf '%s\n' "$l" | sed -E 's/^error: [^:]*:([0-9]+):([0-9]+):.*/\1:\2/'
        }
        ref="$("$BIN" --test-typechecker "$esk" 2>&1 | loc)"
        got="$(printf '%s\n' "$out" | loc)"
        if [ -n "$wm" ] && [ -n "$ref" ] && [ "$ref" != "$got" ]; then
            echo "  FAIL  errors/$base  (reported at ${got:-?}, the C++ checker at $ref)"; fail=1
        else
            echo "  ok    errors/$base"
        fi
    fi
done

# ── diagnostic text: the "did you mean" hints and the deprecation warnings ──
# Every line carrying a hint or a `deprecated` warning must be the same in both
# checkers, byte for byte (with and without -Wno-deprecated).
echo "Hint and deprecation text (byte-exact):"
for esk in tests/errors/did_you_mean_*.esk tests/warnings/deprecated_use.esk tests/errors/match_*nonexhaustive*.esk \
           tests/warnings/string_compare.esk tests/warnings/packed_address.esk tests/warnings/dangling_pointer.esk \
           tests/warnings/frame_larger.esk tests/warnings/format.esk tests/warnings/unused_result.esk \
           tests/warnings/await_holding_lock.esk; do
    [ -e "$esk" ] || continue
    for flags in "" "-Wno-deprecated" "-Wno-unused-result -Wno-await-holding-lock"; do
        pick() { grep -E "did you mean|warning: '.*' is deprecated|non-exhaustive match|\[-W[a-z-]+\]" || true; }
        ref="$("$BIN" --test-typechecker $flags "$esk" 2>&1 | pick)"
        got="$(ESKIU_ROOT="$(pwd)" "$TCBIN" --test-typechecker $flags "$esk" 2>&1 | pick)"
        if [ -z "$flags" ] && [ -z "$ref" ]; then
            echo "  FAIL  $esk  (the C++ checker printed no hint or warning)"; fail=1
        elif [ "$ref" != "$got" ]; then
            echo "  FAIL  $esk $flags"; echo "$ref" | sed 's/^/    C++:  /'; echo "$got" | sed 's/^/    self: /'; fail=1
        else
            echo "  ok    $esk $flags"
        fi
    done
done

# ── -Wall / -Wextra lint: every warning line, byte for byte, in the same order ──
# (the three corpus files hold signed/unsigned comparisons for -Wextra).
echo "Lint warnings under -Wall (byte-exact):"
for esk in tests/warnings/*.esk tests/sizeof_mixed_sign.esk tests/const_fold_typed_c.esk tests/bitfield_promote.esk; do
    [ -e "$esk" ] || continue
    for flags in "-Wall" "-Wall -Wextra"; do
        ref="$("$BIN" --test-typechecker $flags "$esk" 2>&1 | grep 'warning:' || true)"
        got="$(ESKIU_ROOT="$(pwd)" "$TCBIN" --test-typechecker $flags "$esk" 2>&1 | grep 'warning:' || true)"
        if [ "$ref" != "$got" ]; then
            echo "  FAIL  $esk $flags"; diff <(echo "$ref") <(echo "$got") | sed 's/^/    /'; fail=1
        else
            echo "  ok    $esk $flags"
        fi
    done
done

echo "----"
if [ "$fail" -eq 0 ]; then echo "tc parity: OK"; else echo "tc parity: MISMATCH"; fi
exit "$fail"
