#!/usr/bin/env bash
# Parity gate for the self-hosted parser (selfhost/parser.esk) vs the C++ parser.
#
# The Eskiu driver is compiled once to a native binary, then run per file. For each
# file we run BOTH parsers, strip the C++ `--test-parser` banner, and raw-`diff` the
# AST dumps (the Eskiu driver prints the dump in the exact ast_printer.cpp format).
# Byte-identical = parity.
#
# Usage: tests/selfhost/parse_parity.sh [file.esk ...]
#   no args   -> the synthetic corpus under tests/selfhost/parse_inputs/
#   --full    -> synthetic corpus and every tests/*.esk, including preprocessed files
# Green (exit 0) = byte-identical AST dumps for every file.

set -u
cd "$(dirname "$0")/../.." || exit 2

BIN="${ESKIUC:-}"
if [ -z "$BIN" ]; then
    if [ -x build/eskiuc ]; then BIN=build/eskiuc
    elif command -v eskiuc >/dev/null 2>&1; then BIN=eskiuc
    else echo "parse_parity: cannot find eskiuc (set ESKIUC or build it)"; exit 2; fi
fi

DRIVER=selfhost/esk_main.esk

# Compile the Eskiu driver ONCE to a native binary and run that per file — far
# faster than `eskiuc run DRIVER FILE` (which recompiles the driver every time),
# which is what makes the full corpus viable in CI.
PBIN="$(mktemp -t parse_main.XXXXXX)"
trap 'rm -f "$PBIN"' EXIT
if ! "$BIN" "$DRIVER" -o "$PBIN" >/dev/null 2>/tmp/parsebuild.$$; then
    echo "parse_parity: failed to build $DRIVER"; cat /tmp/parsebuild.$$; rm -f /tmp/parsebuild.$$; exit 2
fi
rm -f /tmp/parsebuild.$$

if [ "${1:-}" = "--full" ]; then
    files=(tests/selfhost/parse_inputs/*.esk tests/*.esk)
elif [ "$#" -gt 0 ]; then
    files=("$@")
else
    files=(tests/selfhost/parse_inputs/*.esk)
fi

python3 tests/selfhost/compare_dumps.py "$BIN" "$PBIN" --test-parser "${files[@]}"
