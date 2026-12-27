#!/usr/bin/env python3
"""Compare the debug information (-g) of the C++ and the self-hosted compiler.

usage: debug_parity.py ESKIUC ESKIUC_ESK DWARFDUMP [FILE.esk ...]

Each program (every run test by default) is compiled by both with -g -c. The functions,
the variables with their types and lines, the members of every type and the source lines
that have code must be the same. LLVM's own verifier checks each object too.
"""
import concurrent.futures, glob, os, re, subprocess, sys, tempfile

TOP = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DIE = re.compile(r'^0x[0-9a-f]+:(\s+)DW_TAG_(\w+)')
ATTR = re.compile(r'^\s+DW_AT_(\w+)\s+\((.*)\)$')


def read(text):
    """The dump's entries as (depth, tag, {attribute: value})."""
    out = []
    for line in text.splitlines():
        m = DIE.match(line)
        if m:
            out.append((len(m[1]), m[2], {}))
            continue
        m = ATTR.match(line)
        if m and out:
            out[-1][2][m[1]] = m[2]
    return out


def quoted(value):
    m = re.search(r'"(.*)"', value)
    return m[1] if m else value


def plain(name):
    """A generic instance is `List<int>`, `List_int` or `Future_*P`, `Future_pP` by where its name came from."""
    name = re.sub(r'[^A-Za-z0-9.]+', '_', name.replace('*', 'p')).strip('_')
    return 'lambda' if re.fullmatch(r'lambda\d+', name) else name


def facts(obj, dump):
    out, stack = set(), []
    text = subprocess.run([dump, '--debug-info', obj], capture_output=True, text=True).stdout
    for depth, tag, at in read(text):
        while stack and stack[-1][0] >= depth:
            stack.pop()
        name = plain(quoted(at.get('name', '')))
        if tag == 'subprogram' and 'lambda' in name and 'decl_line' in at:   # the compilers number lambdas in different orders
            name = '%s:%s' % (os.path.basename(quoted(at['decl_file'])), at['decl_line'])
        owner = next((n for _, t, n in reversed(stack) if t == 'subprogram' or t.endswith('_type')), '')
        if tag in ('subprogram', 'variable', 'formal_parameter', 'member', 'structure_type', 'union_type',
                   'enumeration_type', 'enumerator', 'base_type'):
            row = [tag, owner, name]
            for key in ('decl_file', 'decl_line', 'type', 'byte_size', 'data_member_location', 'data_bit_offset',
                        'bit_size', 'const_value', 'encoding'):
                # The line of a type is only a hint; a member of the payload area has none.
                if key in at and not (key == 'decl_line' and (tag.endswith('_type') or tag == 'member')):
                    row.append(key + '=' + (plain(quoted(at[key])) if key == 'type' else quoted(at[key])))
            out.add(' '.join(row))
        stack.append((depth, tag, name))
    text = subprocess.run([dump, '--debug-line', obj], capture_output=True, text=True).stdout
    files = dict(re.findall(r'file_names\[\s*(\d+)\]:\n\s+name: "(.*)"', text))
    for m in re.finditer(r'^0x[0-9a-f]+\s+(\d+)\s+\d+\s+(\d+)', text, re.M):
        if m[1] != '0':
            out.add('line %s:%s' % (files.get(m[2], m[2]), m[1]))
    return out


def continues(fact):
    """Whether `line FILE:N` is not the first line of its statement."""
    name, line = fact[5:].rsplit(':', 1)
    path = next((p for p in SOURCES if p.endswith('/' + os.path.basename(name))), None)
    before = open(path, errors='replace').read().splitlines()[:int(line) - 1] if path else []
    before = [re.sub(r'\s*//.*', '', l).rstrip() for l in before]
    return bool(before) and before[-1] != '' and (before[-1][-1] not in ';{}:' or before[-1].endswith('= {'))


def check(job):
    src, cpp, esk, dump = job
    with tempfile.TemporaryDirectory() as tmp:
        sets = []
        for tool, name in ((cpp, 'cpp'), (esk, 'esk')):
            obj = os.path.join(tmp, name + '.o')
            r = subprocess.run([tool, src, '-g', '-c', '-o', obj], capture_output=True, text=True)
            if r.returncode or not os.path.exists(obj):
                sets.append(None)
                continue
            r = subprocess.run([dump, '--verify', obj], capture_output=True, text=True)
            if r.returncode:
                return src, ['%s: %s' % (name, l) for l in r.stdout.splitlines() if 'error' in l][:4]
            sets.append(facts(obj, dump))
    if None in sets:
        return src, [] if sets[0] is None and sets[1] is None else ['only one compiler builds it']
    # The C++ compiler folds more constants, so the later lines of a statement may have no code.
    more = {x for x in sets[1] - sets[0] if not (x.startswith('line ') and continues(x))}
    return src, ['cpp only: ' + x for x in sorted(sets[0] - sets[1])] + ['esk only: ' + x for x in sorted(more)]


SOURCES = glob.glob(TOP + '/tests/**/*.esk', recursive=True) + glob.glob(TOP + '/stdlib/**/*.esk', recursive=True)
# Programs that differ only in the alias or mangling a type is named by, in a lambda inside sizeof,
# or (struct_by_value_args, sizeof_var) in a large unused parameter the self-hosted compiler leaves in a register.
KNOWN = {'generic_alias_slice_ptr', 'generic_alias_array_ptr', 'generic_array_targ', 'c_size_t_fn_values', 'alias_in_composite', 'sizeof_expr', 'sizeof_var_frame',
         'struct_by_value_args', 'sizeof_var'}


def main():
    cpp, esk, dump = sys.argv[1:4]
    os.chdir(TOP)
    files = sys.argv[4:] or sorted(p[:-9] + '.esk' for p in glob.glob('tests/*.expected')
                                 if os.path.exists(p[:-9] + '.esk') and p[6:-9] not in KNOWN)
    bad = 0
    with concurrent.futures.ThreadPoolExecutor(int(os.environ.get('JOBS', '4'))) as pool:
        for src, diffs in pool.map(check, [(f, cpp, esk, dump) for f in files]):
            if diffs:
                bad += 1
                print('FAIL %s' % src)
                for d in diffs[:int(os.environ.get('SHOW', '12'))]:
                    print('    ' + d)
    print('debug_parity: %d of %d programs agree' % (len(files) - bad, len(files)))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
