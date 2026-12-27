"""Parser contract. Inputs intentionally need not type-check."""
import os
from pathlib import Path
import re
import tempfile

from compare_dumps import compare, dump

seed = os.getenv('ESKIUC', 'build/eskiuc')
driver = os.getenv('ESKIUC_SELFHOST', 'build/eskiuc-esk')

# Require the intended parse even if both front ends regress in the same way.
valid = {
    'empty_enum': ('enum Empty {}', 'EnumDecl'),
    'empty_match': ('int f(){match x {}}', 'MatchStmt'),
    'empty_payload': ('enum E{A()} int f(){match x {A()->return 1;}}', 'MatchStmt'),
    'struct_condition': ('int f(){if(Point{x:1}.x) return 2;}', 'StructInitExpr'),
    'nullable_fn': ('int f(){let g: ?fn()->int;}', 'VarDecl: g: ?fn()->int'),
    'extern': ('extern int print(string fmt, ...);', 'ExternDecl: print'),
    'intrinsic': ('intrinsic int popcount(int x);', 'IntrinsicDecl'),
    'prototype': ('int f(int x);', 'FunctionDecl: f'),
    'attribute': ('deprecated("old") export int f(){return 1;}', 'FunctionDecl: f'),
    'aggregate': ('packed struct Bits{uint a:3; uint :0;} union U{int x; float y;}',
                  'StructDecl: Bits;UnionDecl: U'),
    'contract': ('interface I{int f(int x);} struct S{int n=2; int f(int x){return x;}}',
                 'InterfaceDecl;StructDecl'),
    'enum_values': ('enum E{X=-1,Y=1+2,Z}', 'EnumDecl'),
    'qualifiers': ('int f(){static int x; volatile const let a: int=1;}', 'VarDecl: x;VarDecl: a'),
    'literals': ('int f(){let a: int[2]={1,2,}; return S{1,2,}.x;}', 'ArrayLitExpr;StructInitExpr'),
    'loop_forms': ('int f(){while(x){continue;} do {break;} while(y);}', 'WhileStmt;ContinueStmt;DoWhileStmt'),
    'dangling_else': ('int f(){if(x) if(y) return a; else return b;}', 'IfStmt;IfStmt;Else'),
    'cleanup': ('int f(){defer f(); errdefer g();}', 'DeferStmt;DeferStmt (err)'),
    'thread': ('int f(){thread_join(thread_create(g));}', 'ThreadJoinStmt;ThreadCreateExpr'),
    'asm': ('int f(){asm("nop" : "=r"(x) : "r"(y) : "memory");}', 'AsmStmt'),
    'ownership': ('int f(){free_closure(g);return alloc_with(a,int,3);}', 'FreeClosureExpr;AllocWithExpr'),
    'async': ('async int f(){return await g();}', 'AwaitExpr'),
    'right_assoc': ('int f(){a=b=c;}', 'BinaryExpr: =;IdentExpr: a;BinaryExpr: =;IdentExpr: b'),
    'unary': ('int f(){return !~(-x);}', 'UnaryExpr: !;UnaryExpr: ~;UnaryExpr: -'),
    'numeric': ('int f(){ return 0x_FF + 0b_10 + 017 + 1_000 + 1.2e-3; }', 'LiteralExpr(FLOAT)'),
    'macro': ('#define twice(x) ((x)+(x))\nint f(){return twice(3);}', 'BinaryExpr: +'),
    'context': ('int f(){int type=1; int export=2; return type+export;}', 'IdentExpr: export'),
    'alias': ('type Count = int; Count f(){return (Count)1;}', 'CastExpr'),
    'enum': ('enum Maybe<T> { None, Some(T), }', 'EnumDecl'),
    'bounded': ('T f<T: A+B>(T x){return x;}', 'FunctionDecl: f'),
    'nested': ('struct Box<T>{ T x; } int f(){return get<Box<int>>(x);}', 'TemplateCallExpr'),
    'compare': ('int f(){return g(a < b, c > (d));}', 'BinaryExpr: <;BinaryExpr: >'),
    'shift': ('int f(){return x < y >> 1;}', 'BinaryExpr: <;BinaryExpr: >>'),
    'pointer': ('int f(){let a: *int[4]; let b: int* const; let p: *?*int; let q: ?const *int;}', 'VarDecl'),
    'multiply': ('int f(){int x; x * y;}', 'BinaryExpr: *'),
    'group': ('int f(){return (x) + y;}', 'BinaryExpr: +'),
    'sizeof': ('int f(){return sizeof(int) + sizeof(*p);}', 'sizeof(int);sizeof(<expr>)'),
    'trailing': ('int f(){run(x) { tick(); }}', 'LambdaExpr'),
    'lambda': ('int f(){fn(int)->int g = int(int x){return x;};}', 'LambdaExpr'),
    'label': ('int f(){outer: for(i in 0..n) {break outer;}}', 'ForStmt (label: outer)'),
    'loop': ('int f(){for(int i=0;i<n;i++){} for(;;){} for(x in xs){}}', 'ForStmt;ForStmt;ForInStmt'),
    'match': ('int f(){match x {Some(v)->return v; _->return 0;}}', 'MatchStmt'),
    'switch': ('int f(){switch(x){default:break; case 2:break;}}', 'SwitchStmt'),
    'catch': ('int f(){try {throw x;} catch(int i){} catch(_){} finally{}}', 'TryStmt'),
    'slice': ('int f(){return a[lo..hi][0];}', 'IndexExpr;IndexExpr (slice)'),
    'member': ('int f(){return j.int(5);}', 'MemberExpr: .int'),
    'ternary': ('int f(){return a?b:c?d:e;}', 'TernaryExpr;TernaryExpr'),
    'postfix': ('int f(){return g(a()?, b?c:d);}', 'QuestionExpr;TernaryExpr'),
    'both': ('int f(){return cond ? (g()?) : h()?;}', 'TernaryExpr;QuestionExpr;QuestionExpr'),
    'field': ('int f(){return g()? + Point{x:1}.x;}', 'QuestionExpr;StructInitExpr'),
    'precedence': ('int f(){return a || b && c == d << e + f * g;}',
                   'BinaryExpr: ||;BinaryExpr: &&;BinaryExpr: ==;BinaryExpr: <<;BinaryExpr: +;BinaryExpr: *'),
}
# Cover every binary and compound assignment spelling in the precedence table.
levels = ['||', '&&', '|', '^', '&', '== !=', '< > <= >=', '<< >>', '+ -', '* / %']
precedence = {op: level for level, group in enumerate(levels) for op in group.split()}
for op in precedence:
    valid['binary_' + str(len(valid))] = ('int f(){return a ' + op + ' b;}', 'BinaryExpr: ' + op)
for op in '+ - * / % & | ^ << >>'.split():
    valid['assign_' + str(len(valid))] = ('int f(){a ' + op + '= b;}', 'BinaryExpr: =;BinaryExpr: ' + op)

invalid = {
    'leading_dot': 'float x=.5;',
    'bare_decl': 'int f(){if(x) int y;}',
    'radix': 'int x = 0x;',
    'separator': 'int x = 1__2;',
    'macro_error': '#error rejected\n',
    'enum_bound': 'enum E<T: A> { V(T) }',
    'constraint': 'T f<T: A+>(T x){return x;}',
    'pointer_after_array': 'int f(){let p: int[2]*;}',
    'nullable_const': 'int f(){let p: ?*int const;}',
    'fn_comma': 'int f(){let g: fn(int x int)->int;}',
    'template_close': 'int f(){let g: Box<int;}',
    'fn_arrow': 'int f(){let g: fn(int) int;}',
    'semicolon': 'int f(){for(int i=0;;i<n;i++) {}}',
    'range': 'int f(){for(i in 0..) {}}',
    'label': 'int f(){bad: return 1;}',
    'catch_name': 'int f(){try {} catch(int){}}',
    'arm': 'int f(){match x { A => return 0; }}',
    'ternary': 'int f(){return a ? b : ;}',
    'group': 'int f(){return (x + y;}',
    'slice': 'int f(){return a[1..];}',
}

grammar = Path('docs/lang/grammar.md').read_text()
reserved = set(grammar.split('### Keywords (reserved)')[1].split('```')[1].split())
table = Path('lexer/lexer.cpp').read_text().split('Lexer::keywords = {')[1].split('};')[0]
actual = set(re.findall(r'\{"(\w+)"', table))
if reserved != actual:
    raise SystemExit(f'keyword drift: {reserved ^ actual}')

failures = []
with tempfile.TemporaryDirectory() as tmp:
    for name, (source, markers) in valid.items():
        path = Path(tmp, name + '.esk')
        path.write_text(source)
        if not compare(seed, driver, '--test-parser', str(path)):
            failures.append(name)
            continue
        ast = dump(driver, '--test-parser', str(path)).stdout.decode()
        for marker in markers.split(';'):
            if marker not in ast:
                failures.append(f'{name}: missing {marker}')
                break
            ast = ast.split(marker, 1)[1]
    # All binary levels associate to the left. Use explicit parentheses
    # as the oracle and batch the pairs to keep CI startup costs low.
    plain, grouped = [], []
    for left, lp in precedence.items():
        for right, rp in precedence.items():
            plain.append(f'a {left} b {right} c')
            grouped.append(f'(a {left} b) {right} c' if lp >= rp else f'a {left} (b {right} c)')
    path = Path(tmp, 'pairs.esk')
    trees = []
    for expressions in (plain, grouped):
        path.write_text('int f(){' + ''.join(f'use({e});' for e in expressions) + '}')
        if not compare(seed, driver, '--test-parser', str(path)):
            failures.append('binary operator pairs')
        trees.append(dump(driver, '--test-parser', str(path)).stdout)
    if trees[0] != trees[1]:
        failures.append('binary precedence or associativity differs from explicit grouping')

    for name, source in invalid.items():
        path = Path(tmp, name + '.esk')
        path.write_text(source)
        results = [dump(b, '--test-parser', str(path)) for b in (seed, driver)]
        errors = [r.stderr.splitlines()[:1] for r in results]
        if (any(r.returncode != 1 for r in results) or not errors[0]
                or not errors[0][0].startswith(b'error:') or errors[0] != errors[1]):
            failures.append(f'{name}: {errors}')
if failures:
    raise SystemExit('\n'.join(failures))
print(f'{len(actual)} keywords, {len(valid)} AST checks, {len(plain)} operator pairs, {len(invalid)} rejections')
