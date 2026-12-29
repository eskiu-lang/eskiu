#!/usr/bin/env python3
"""Check docs/lang/spec.md against both compilers.

    python3 -B tests/spec/check.py [SECTION]     # 5.8 runs the claims of section 5.8

The .txt files hold a program per claim of the specification. ESKIUC and ESKIUC_SELFHOST name
the compilers (build/eskiuc and build/eskiuc-esk), CLANG the self-hosted one's linker."""
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[2]
compilers = [os.path.abspath(os.getenv('ESKIUC', root / 'build/eskiuc')),
             os.path.abspath(os.getenv('ESKIUC_SELFHOST', root / 'build/eskiuc-esk'))]
env = dict(os.environ, ESKIU_ROOT=str(root))


def claims():
    for path in sorted((root / 'tests/spec').glob('*.txt')):
        for block in re.split(r'^@@ ', path.read_text(), flags=re.M)[1:]:
            head, source = block.split('\n', 1)
            name, expected = head.split(' | ', 1)
            yield name, expected.strip(), source


def run(compiler, expected, source, stem):
    """What went wrong, or None."""
    Path(stem + '.esk').write_text(source)
    built = subprocess.run([compiler, stem + '.esk', '-o', stem + '.out'], capture_output=True,
                           text=True, errors='replace', env=env, timeout=120)
    message = built.stderr + built.stdout
    kind, _, want = expected.partition(' ')
    if kind == 'ERR':
        if built.returncode == 0:
            return 'compiled, but the specification rejects it'
        # A crash or an error of the back end is not a rejection.
        if built.returncode != 1 or not re.search(r'^error: .*\.esk:\d+:\d+: ', message, re.M):
            return 'no located error: ' + message.strip()[:300]
        return None if want in message else 'another error: ' + message.strip()[:300]
    if built.returncode != 0:
        return 'rejected: ' + message.strip()[:300]
    ran = subprocess.run([stem + '.out'], capture_output=True, text=True, errors='replace', timeout=20)
    if ran.returncode != 0:
        return f'exit status {ran.returncode}'
    if kind == 'OUT' and ran.stdout.strip() != want:
        return f'printed {ran.stdout.strip()!r}, expected {want!r}'
    return None


def main():
    only = sys.argv[1] if len(sys.argv) > 1 else ''
    chosen = [c for c in claims() if not only or c[0].split()[0] == only]
    with tempfile.TemporaryDirectory() as work, ThreadPoolExecutor(int(os.getenv('JOBS', '4'))) as pool:
        jobs = [(name, Path(compiler).name,
                 pool.submit(run, compiler, expected, source, f'{work}/{i}_{j}'))
                for i, (name, expected, source) in enumerate(chosen)
                for j, compiler in enumerate(compilers)]
        failed = [(name, compiler, job.result()) for name, compiler, job in jobs if job.result()]
    for name, compiler, why in failed:
        print(f'FAIL  {name} ({compiler}): {why}')
    print(f'{len(chosen)} claims, {len(compilers)} compilers, {len(failed)} failures')
    return 1 if failed or not chosen else 0


if __name__ == '__main__':
    sys.exit(main())
