"""Compare lexer or parser output without decoding embedded bytes."""
import difflib
import os
import subprocess
import sys


def dump(binary, mode, path):
    return subprocess.run([binary, mode, path], capture_output=True,
                          env=dict(os.environ, ESKIU_ROOT=os.getcwd()))


def compare(seed, driver, mode, path):
    ref = dump(seed, mode, path)
    got = dump(driver, mode, path)
    # These malformed inputs also exercise lexer recovery after an error.
    negative = mode == '--test-lexer' and path in {
        f'tests/selfhost/inputs/{name}.esk' for name in
        ('nul_byte', 'numbers', 'strings', 'unterminated_string_eof')
    }
    if ref.returncode != int(negative) or got.returncode != ref.returncode or (
            negative and (not ref.stderr or ref.stderr != got.stderr)):
        print(path, ref.returncode, got.returncode, ref.stderr, got.stderr)
        return False
    raw = ref.stdout
    header, rule, body = raw.split(b'\n', 2)
    body, end, footer = body.rstrip(b'\n').rsplit(b'\n', 2)
    lexer = mode == '--test-lexer'
    if not (header.startswith(b'Tokenizing: ' if lexer else b'Parsing: ')
            and rule == end and rule and not rule.strip(b'=')
            and (footer.startswith(b'Total tokens: ') if lexer else footer == b'Parse succeeded!')):
        raise ValueError(f'{path}: unexpected compiler banner')
    actual = got.stdout
    expected = body + b'\n'
    if expected != actual:
        sys.stdout.buffer.writelines(difflib.diff_bytes(
            difflib.unified_diff, expected.splitlines(True), actual.splitlines(True)))
        return False
    return True


if __name__ == '__main__':
    seed, driver, mode, *files = sys.argv[1:]
    passed = 0
    for path in files:
        ok = compare(seed, driver, mode, path)
        print('ok   ' if ok else 'FAIL ', path)
        passed += ok
    print(f'parity: {passed}/{len(files)} files match')
    sys.exit(not files or passed != len(files))
