"""Typed values of every binary operator pair, checked against a C compiler.

Both front ends can share a mistake, so the expected values come from C, whose
precedence, conversions and short circuits the specification adopts. Each operand
is a call that counts itself, so a skipped or repeated operand also shows up.
"""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

seed = os.path.abspath(os.getenv('ESKIUC', 'build/eskiuc'))
driver = os.path.abspath(os.getenv('ESKIUC_SELFHOST', 'build/eskiuc-esk'))
cc = os.getenv('CC', 'cc')
OPS = '|| && | ^ & == != < > <= >= << >> + - * / %'.split()
INTEGER_ONLY = set('| ^ & << >> %'.split())
BOOLEAN = set('|| && == != < > <= >='.split())
# The second and third values keep every shift count in range and every divisor nonzero.
TYPES = {'int': ('int', -100), 'uint': ('unsigned', 100), 'int8': ('signed char', -100),
         'uint8': ('unsigned char', 200), 'int16': ('short', -3000), 'int64': ('long long', -5000000000),
         'uint64': ('unsigned long long', 5000000000), 'float': ('float', 2.5), 'double': ('double', -2.5)}
TRIPLES = [('int', 'int', 'int'), ('int', 'uint', 'int8'), ('uint8', 'uint8', 'int16'), ('int64', 'uint', 'int'),
           ('int8', 'uint64', 'uint8'), ('uint', 'int64', 'int16'), ('uint64', 'int', 'uint'),
           ('float', 'int', 'double'), ('int', 'float', 'uint8'), ('double', 'int64', 'float')]


def expressions(types):
    floats = [t in ('float', 'double') for t in types]
    for left in OPS:
        for right in OPS:
            # Skip only what neither language accepts: integer operators on floats.
            if any(floats) and (left in INTEGER_ONLY or right in INTEGER_ONLY):
                continue
            yield f'a() {left} b() {right} c()', not ({left, right} & BOOLEAN)
    for op in OPS:
        if not (any(floats) and op in INTEGER_ONLY):
            yield f'a() {op} b() ? b() : c()', True
            yield f'!a() {op} -b()', False
    if not any(floats):
        yield '~a() + b() * -c()', True
        # Two arms of one narrow type keep it in Eskiu; C promotes them to int.
        yield 'a() ? b() : c() ? a() : b()', types[0] != types[1]


def program(types, eskiu):
    floating = any(t in ('float', 'double') for t in types)
    out = [] if eskiu else ['#include <stdio.h>', '#include <stdbool.h>']
    if eskiu:
        out.append('import <io>;')
    out.append('int calls = 0;')
    for name, kind, value in zip('abc', types, (None, 7, 3)):
        value = TYPES[kind][1] if value is None else value
        spelled = kind if eskiu else TYPES[kind][0]
        out.append(f'{spelled} {name}() {{ calls = calls + 1; return ({spelled})({value}); }}')
    wide = ('double' if floating else 'int64') if eskiu else ('double' if floating else 'long long')
    out.append('int main() {')
    for number, (expr, sized) in enumerate(expressions(types)):
        size = f'(int)sizeof({expr})' if sized else '0'
        fmt = '%.17g' if floating else '%lld'
        out.append(f'  calls = 0; {{ {wide} v = ({wide})({expr}); '
                   f'printf("{number} {fmt} calls %d size %d\\n", v, calls, {size}); }}')
    return '\n'.join(out + ['  return 0;', '}', ''])


def run(command, **kw):
    done = subprocess.run(command, capture_output=True, text=True, **kw)
    if done.returncode:
        raise SystemExit(f'{command}: {done.returncode}\n{done.stderr[:2000]}')
    return done.stdout


failures, checked = [], 0
with tempfile.TemporaryDirectory() as tmp:
    for types in TRIPLES:
        name = '_'.join(types)
        esk, c = Path(tmp, name + '.esk'), Path(tmp, name + '.c')
        esk.write_text(program(types, True))
        c.write_text(program(types, False))
        exprs = [e for e, _ in expressions(types)]
        run([cc, '-w', '-Wno-parentheses', '-fwrapv', '-ffp-contract=off', c, '-o', f'{tmp}/c'])
        want = run([f'{tmp}/c']).splitlines()
        checked += len(want)
        for label, compiler in (('seed', seed), ('selfhost', driver)):
            run([compiler, esk, '-o', f'{tmp}/{label}'])
            got = run([f'{tmp}/{label}']).splitlines()
            if len(got) != len(want):
                failures.append(f'{label} {name}: {len(got)} lines, expected {len(want)}')
            for expr, g, w in zip(exprs, got, want):
                if g != w:
                    failures.append(f'{label} {name}: {expr}: got {g}, C gives {w}')
if failures:
    print('\n'.join(failures[:40]), file=sys.stderr)
    raise SystemExit(f'{len(failures)} differences')
print(f'{checked} typed expressions match C in both compilers')
