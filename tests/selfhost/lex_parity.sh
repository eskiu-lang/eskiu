#!/usr/bin/env bash
# Parity gate for the self-hosted lexer (selfhost/lexer.esk) vs the C++ lexer.
#
# The Eskiu driver is compiled once to a native binary, then run per file. For
# each corpus file we run BOTH lexers. The Eskiu driver emits token lines in
# the EXACT format of the C++ `--test-lexer` (same padding, same decoded values),
# so we just strip the C++ banner/separators/total and raw-`diff` the token
# streams. Byte-identical = parity (embedded newlines in string values, decoded
# identically on both sides, match too — no fragile re-parsing of the output).
#
# Usage: tests/selfhost/lex_parity.sh [file.esk ...]
#   no args   -> the synthetic corpus under tests/selfhost/inputs/
#   --full    -> synthetic corpus and every tests/*.esk, including preprocessed files
# Green (exit 0) = byte-identical token streams for every file.

set -u
cd "$(dirname "$0")/../.." || exit 2

BIN="${ESKIUC:-}"
if [ -z "$BIN" ]; then
    if [ -x build/eskiuc ]; then BIN=build/eskiuc
    elif command -v eskiuc >/dev/null 2>&1; then BIN=eskiuc
    else echo "lex_parity: cannot find eskiuc (set ESKIUC or build it)"; exit 2; fi
fi

DRIVER=selfhost/esk_main.esk

# Compile the Eskiu driver ONCE to a native binary and run that per file — far
# faster than `eskiuc run DRIVER FILE` (which recompiles the driver every time),
# which is what makes the full corpus viable in CI.
LEXBIN="$(mktemp -t lex_main.XXXXXX)"
trap 'rm -f "$LEXBIN"' EXIT
if ! "$BIN" "$DRIVER" -o "$LEXBIN" >/dev/null 2>/tmp/lexbuild.$$; then
    echo "lex_parity: failed to build $DRIVER"; cat /tmp/lexbuild.$$; rm -f /tmp/lexbuild.$$; exit 2
fi
rm -f /tmp/lexbuild.$$

if [ "${1:-}" = "--full" ]; then
    files=(tests/selfhost/inputs/*.esk tests/*.esk)
elif [ "$#" -gt 0 ]; then
    files=("$@")
else
    files=(tests/selfhost/inputs/*.esk)
fi

python3 tests/selfhost/compare_dumps.py "$BIN" "$LEXBIN" --test-lexer "${files[@]}"
