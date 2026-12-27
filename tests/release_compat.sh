#!/usr/bin/env bash
# Usage: tests/release_compat.sh 0.18.0 /path/to/release/bin/eskiuc
# Read fixtures from immutable release revisions, independent of candidate changes.
set -euo pipefail
cd "$(dirname "$0")/.."
case ${1:-} in
    0.17.1) rev=4ef5c38939c73c2cdf975211564fa9943008fb12 ;;
    0.18.0) rev=05bb98ee034d621a2ddcb4d5764ff57979fa1c34 ;;
    *) echo 'Expected 0.17.1 or 0.18.0 and the corresponding compiler path' >&2; exit 2 ;;
esac
old=${2:?missing baseline compiler}
new=${ESKIUC:-build/eskiuc}
unset ESKIU_ROOT
export ESKIU_NO_CACHE=1
version=$("$old" --version)
[[ $version == "Eskiu $1 "* ]] || { echo "Unexpected baseline: $version" >&2; exit 1; }
echo "Baseline: $version ($rev)"
echo "Candidate: $("$new" --version)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# The release uses its bundled library. The candidate uses the checkout by default.
candidate() { ESKIU_ROOT="${CANDIDATE_ROOT:-$PWD}" "$new" "$@"; }
for name in template_vs_compare closure_escape either_stdlib question_other_value; do
    git show "$rev:tests/$name.esk" > "$work/$name.esk"
    git show "$rev:tests/$name.expected" > "$work/$name.expected"
    for compiler in "$old" candidate; do
        "$compiler" "$work/$name.esk" -o "$work/program"
        "$work/program" > "$work/out"
        diff -u "$work/$name.expected" "$work/out"
    done
    echo "compatible  $name"
done

git show "$rev:tests/warnings/deprecated_use.esk" > "$work/deprecated_use.esk"
sed -n 's|^// EXPECT-WARNING: ||p' "$work/deprecated_use.esk" > "$work/expected"
test -s "$work/expected"
for compiler in "$old" candidate; do
    "$compiler" --test-typechecker "$work/deprecated_use.esk" > "$work/log" 2>&1
    grep 'warning:' "$work/log" | sed 's|^.*/deprecated_use.esk:|deprecated_use.esk:|' > "$work/actual"
    diff -u "$work/expected" "$work/actual"
done
echo 'compatible  deprecation warnings'

# Historical export_c exercises struct, union and scalar calls from C.
git show "$rev:tests/export_c.esk" > "$work/export_c.esk"
git show "$rev:tests/export_c.c" > "$work/export_c.c"
git show "$rev:tests/export_c.expected" > "$work/export_c.expected"
"${CC:-clang}" -c "$work/export_c.c" -o "$work/caller.o"
"$old" -c "$work/export_c.esk" -o "$work/old.o"
candidate -c "$work/export_c.esk" -o "$work/new.o"
for obj in old new; do
    "${CC:-clang}" "$work/$obj.o" "$work/caller.o" -o "$work/abi"
    "$work/abi" > "$work/out"
    diff -u "$work/export_c.expected" "$work/out"
done
echo 'compatible  C exports'

# Cross-link the two compiler versions through stable extern/export symbols.
cat > "$work/library.esk" <<'SRC'
struct Pair { int x; int y; }
export Pair flip(Pair p) { return Pair{x: p.y, y: p.x}; }
SRC
cat > "$work/client.esk" <<'SRC'
struct Pair { int x; int y; }
extern Pair flip(Pair p);
int main() {
    Pair q = flip(Pair{x: 3, y: 7});
    if (q.x != 7 || q.y != 3) { return 1; }
    return 0;
}
SRC
for side in library client; do
    "$old" -c "$work/$side.esk" -o "$work/$side-old.o"
    candidate -c "$work/$side.esk" -o "$work/$side-new.o"
done
for pair in 'old new' 'new old'; do
    read -r lib client <<< "$pair"
    "${CC:-clang}" "$work/library-$lib.o" "$work/client-$client.o" -o "$work/mixed"
    "$work/mixed"
    echo "compatible  $lib library + $client client"
done
