"""Compare a package's public API with a released tag.

Reads docs/api.md, which tools/gen_api.py writes and each package's CI keeps current, so
nothing is built. A declaration that is gone, or whose text differs, is listed. One that is
gone must have been `deprecated` in the released tag; otherwise the exit status is 1.
With --version, the version about to be released, it must also be one that may remove
names: a new minor before 1.0, a new major from then on (docs/lang/stability.md).
Changed declarations need a person: a new optional parameter or field is compatible, a new
required one is not.
"""
import argparse
from pathlib import Path
import re
import subprocess
import sys


def git(repo, *args):
    return subprocess.run(['git', '-C', repo, *args], capture_output=True, text=True)


def declarations(text):
    """{(module, name): declaration}, from the entries of an API reference."""
    found, module = {}, ''
    for section in re.split(r'^(?=###? )', text, flags=re.M):
        head = section.split('\n', 1)[0]
        if head.startswith('## '):
            module = head[3:].strip('` ')
        elif head.startswith('### '):
            block = re.search(r'```eskiu\n(.*?)```', section, re.S)
            text = block.group(1).strip() if block else ''
            names = head[4:].strip('` ').split(', ')
            for name in names:   # constants declared together share an entry
                own = [line for line in text.split('\n') if re.search(rf'\b{re.escape(name)}\b', line)]
                found[module, name] = '\n'.join(own) if len(names) > 1 else text
    return found


def deprecated(repo, tag):
    """Names whose declaration in the tag carries deprecated("...")."""
    source = git(repo, 'grep', '-hE', r'^\s*(export |must_use |async )*deprecated\s*\(', tag, '--', '*.esk').stdout
    return set(re.findall(r'([A-Za-z_]\w*)\s*(?:<[^>()]*>)?\s*\(', source)) - {'deprecated'}


def parse_version(text):
    """(major, minor) of X.Y or X.Y.Z, with or without a `v` and a -suffix; None otherwise."""
    match = re.fullmatch(r'v?([0-9]+)\.([0-9]+)(\.[0-9]+)?(-[0-9A-Za-z.-]+)?', text)
    return match and (int(match[1]), int(match[2]))


def may_remove(old, new):
    return new[0] > old[0] or (old[0] == 0 and new[1] > old[1])


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('package', type=Path, help='checkout of the package')
    parser.add_argument('--since', help='released tag to compare with (default: the latest)')
    parser.add_argument('--to', help='tag or commit to check (default: the working tree)')
    parser.add_argument('--version', help='version about to be released')
    args = parser.parse_args()
    repo = args.package.resolve()
    since = args.since or git(repo, 'describe', '--tags', '--abbrev=0').stdout.strip()
    versions = [parse_version(v) for v in (since, args.version)] if args.version else None
    if versions and None in versions:
        sys.exit(f'{repo.name}: --version compares versions like 1.2.3, and {since} or {args.version} is not one')
    before = git(repo, 'show', f'{since}:docs/api.md')
    if not since or before.returncode:
        sys.exit(f'{repo.name}: no released API reference to compare with')
    if args.to:
        after = git(repo, 'show', f'{args.to}:docs/api.md')
        if after.returncode:
            sys.exit(f'{repo.name}: {args.to} has no docs/api.md')
        after = after.stdout
    else:
        after = (repo / 'docs/api.md').read_text()
    old, new = declarations(before.stdout), declarations(after)
    if not old:
        sys.exit(f'{repo.name}: no declarations read from {since}')
    names = {name for _, name in new}
    notified = deprecated(repo, since)
    failed = False
    for module, name in sorted(old.keys() - new.keys()):
        if name in names:
            print(f'moved    {name} (was in {module})')
        elif versions and not may_remove(*versions):
            print(f'REMOVED  {name} from {module}: {args.version} may not remove names')
            failed = True
        elif name in notified:
            print(f'removed  {name} (deprecated in {since})')
        else:
            print(f'REMOVED  {name} from {module}, not deprecated in {since}')
            failed = True
    for key in sorted(old.keys() & new.keys()):
        if old[key] != new[key]:
            print(f'changed  {key[1]}')
    print(f'{repo.name}: {len(old)} declarations in {since}, {len(new)} now')
    return failed


if __name__ == '__main__':
    sys.exit(main())
