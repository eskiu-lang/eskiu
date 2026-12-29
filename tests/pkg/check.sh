#!/usr/bin/env bash
#
# Package manager checks: eskiuc new / add / build / run / test / fetch, package
# imports, transitive dependencies, conflicts, lock reuse and the errors. Git
# dependencies are local repositories reached through file:// URLs (no network), and
# $ESKIU_HOME points into a temporary directory. When the self-hosted compiler is
# found (ESKIUC_ESK, else eskiuc-esk next to ESKIUC) it builds the same package and
# must report the same import errors at the same line:col.
#
# Usage: tests/pkg/check.sh     (ESKIUC / ESKIUC_ESK pick the compilers)
# Prints "ok NAME" or "FAIL NAME: why" per check, "skip ..." without git; exits 1 on
# any failure.
set -u

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
ESKIUC="${ESKIUC:-$root/build/eskiuc}"
case "$ESKIUC" in /*) ;; *) ESKIUC="$PWD/$ESKIUC" ;; esac
ESK="${ESKIUC_ESK:-$(dirname "$ESKIUC")/eskiuc-esk}"
case "$ESK" in /*) ;; *) ESK="$PWD/$ESK" ;; esac
[[ -x "$ESKIUC" ]] || { echo "FAIL packages: compiler not found at $ESKIUC"; exit 2; }
if ! command -v git > /dev/null 2>&1; then
    echo "skip packages: git not found"
    exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export ESKIU_ROOT="$root"
export ESKIU_HOME="$work/home"
# eskiuc-esk links with $CLANG (default clang); CI names it through $CC (clang-22).
if [[ -z "${CLANG:-}" && -n "${CC:-}" ]]; then export CLANG="${CC%% *}"; fi
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=eskiu GIT_AUTHOR_EMAIL=eskiu@example.com
export GIT_COMMITTER_NAME=eskiu GIT_COMMITTER_EMAIL=eskiu@example.com

fail=0
ok()  { echo "ok $1"; }
bad() { echo "FAIL $1: $2"; fail=1; }

# A git repository at $1 holding the files written by the caller, committed and
# tagged $2.
commit_repo() {
    (cd "$1" && { [[ -d .git ]] || git -c init.defaultBranch=main init -q; } &&
        git add -A && git commit -qm "commit" && { [[ -z "$2" ]] || git tag "$2"; })
}

# ---- leaf: a git package with a tag ----------------------------------------
mkdir -p "$work/src/leaf/src"
printf 'int leaf_value() { return 7; }\n' > "$work/src/leaf/src/core.esk"
commit_repo "$work/src/leaf" v1.0

# ---- mid: a git package (lib.esk) that depends on leaf ----------------------
mkdir -p "$work/src/mid"
cat > "$work/src/mid/eskiu.toml" <<EOF
[package]
name = "mid"   # a comment
version = "1.0.0"

[deps]
leaf = { git = "file://$work/src/leaf", rev = "v1.0" }
EOF
cat > "$work/src/mid/lib.esk" <<'EOF'
import <leaf/core>;
int mid_value() { return leaf_value() * 6; }
EOF
commit_repo "$work/src/mid" ""

# ---- util: a path package ---------------------------------------------------
mkdir -p "$work/util"
printf 'int util_twice(int x) { return x * 2; }\n' > "$work/util/math.esk"

# ---- new ---------------------------------------------------------------------
cd "$work" || exit 2
if "$ESKIUC" new app > /dev/null 2>&1 && [[ -f app/eskiu.toml && -f app/src/main.esk && -f app/.gitignore ]]; then
    ok "new"
else
    bad "new" "missing files"
fi
cd "$work/app" || exit 2
out="$("$ESKIUC" run 2>&1)"
if [[ "$out" == "Hello from app!" ]]; then ok "run/hello"; else bad "run/hello" "got '$out'"; fi
if (cd "$work" && "$ESKIUC" new app > /dev/null 2>&1); then bad "new/exists" "accepted an existing directory"; else ok "new/exists"; fi

# ---- add --path / add --git ---------------------------------------------------
if "$ESKIUC" add util --path ../util > /dev/null 2>&1 && grep -q '^util = { path = "../util" }$' eskiu.toml &&
        grep -q "^util	path	../util$" eskiu.lock; then
    ok "add/path"
else
    bad "add/path" "$(cat eskiu.toml eskiu.lock 2>&1)"
fi
if "$ESKIUC" add mid --git "file://$work/src/mid" > "$work/add.out" 2> "$work/add.err" &&
        grep -q "^mid = { git = \"file://$work/src/mid\" }$" eskiu.toml &&
        grep -q "^mid	git	file://$work/src/mid	HEAD	[0-9a-f]\{40\}$" eskiu.lock &&
        grep -q "^leaf	git	file://$work/src/leaf	v1.0	[0-9a-f]\{40\}$" eskiu.lock; then
    ok "add/git+transitive"
else
    bad "add/git+transitive" "$(cat "$work/add.err" eskiu.toml eskiu.lock 2>&1)"
fi

# ---- build / run / imports ----------------------------------------------------
mkdir -p src tests
cat > src/helper.esk <<'EOF'
int helper() { return 3; }
EOF
cat > src/main.esk <<'EOF'
import <io>;
import <mid>;
import <leaf/core>;
import <util/math>;
import <app/helper>;

int main(int argc, string* argv) {
    printf("%d %d %d %d %d\n", mid_value(), leaf_value(), util_twice(5), helper(), argc - 1);
    return 0;
}
EOF
if "$ESKIUC" build > "$work/build.out" 2>&1 && [[ -x build/app ]] && [[ "$(build/app)" == "42 7 10 3 0" ]]; then
    ok "build"
else
    bad "build" "$(cat "$work/build.out")"
fi
out="$("$ESKIUC" run a b 2>&1)"
if [[ "$out" == "42 7 10 3 2" ]]; then ok "run/args"; else bad "run/args" "got '$out'"; fi
# A leading --dev is the build's (the development profile), not the program's.
out="$("$ESKIUC" run --dev -- a 2>/dev/null)"
if [[ "$out" == "42 7 10 3 1" ]]; then ok "run/dev"; else bad "run/dev" "got '$out'"; fi
# A file inside the package compiled directly uses the lock too.
if "$ESKIUC" src/main.esk -o "$work/direct" > /dev/null 2>&1 && [[ "$("$work/direct")" == "42 7 10 3 0" ]]; then
    ok "compile/file-in-package"
else
    bad "compile/file-in-package" "did not build"
fi

# `eskiuc build FILE.esk` builds that file (with the package's dependencies) in place of
# main, to build/FILE; two files are refused with the command that compiles them.
mkdir -p examples
printf 'import <io>;\nimport <util/math>;\nint main() { printf("%%d\\n", util_twice(21)); return 0; }\n' > examples/tool.esk
if "$ESKIUC" build examples/tool.esk > "$work/build.out" 2>&1 && [[ "$(build/tool)" == "42" ]]; then
    ok "build/file"
else
    bad "build/file" "$(cat "$work/build.out")"
fi
err="$("$ESKIUC" build examples/tool.esk src/main.esk 2>&1)"; code=$?
if [[ $code -ne 0 && "$err" == "error: eskiuc build takes one program file; to compile several files into one program, run eskiuc examples/tool.esk src/main.esk -o OUT" ]]; then
    ok "build/two-files"
else
    bad "build/two-files" "$err"
fi
err="$("$ESKIUC" build examples/none.esk 2>&1)"; code=$?
if [[ $code -ne 0 && "$err" == "error: no file examples/none.esk" ]]; then ok "build/missing-file"; else bad "build/missing-file" "$err"; fi

# ---- test ----------------------------------------------------------------------
printf 'import <mid>;\nint main() { return mid_value() == 42 ? 0 : 1; }\n' > tests/good.esk
printf 'int main() { return 3; }\n' > tests/bad.esk
out="$("$ESKIUC" test 2>&1)"; code=$?
if [[ $code -eq 1 && "$out" == *"FAIL bad (exit 3)"* && "$out" == *"PASS good"* && "$out" == *"1 passed, 1 failed"* ]]; then
    ok "test"
else
    bad "test" "exit $code: $out"
fi
# Every status, N at a time: a crash (signal), a timeout (killed), a build failure; a
# failing test's output is shown under it; filters (substring, glob, file); --json lines.
printf 'extern void abort();\nint main() { abort(); return 0; }\n' > tests/crash.esk
printf 'extern int printf(string f, ...);\nint main() { printf("bad output\\n"); return 3; }\n' > tests/bad.esk
printf 'int main() { int i = 0; while (true) { i = i + 1; } return i; }\n' > tests/slow.esk
printf 'int main() { return nope; }\n' > tests/broken.esk
# abort() ends a Windows program with exit code 3, not a signal: there it is a plain failure
crash_text="FAIL crash (crashed: SIGABRT)"; crash_json='"status":"crashed","exit_code":null,"signal":6,'
crash_counts="1 build-failed, 1 timeout, 1 crashed"; crash_summary='"timeout":1,"crashed":1,'
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*)
    crash_text="FAIL crash (exit 3)"; crash_json='"status":"fail","exit_code":3,"signal":null,'
    crash_counts="1 build-failed, 1 timeout"; crash_summary='"timeout":1,"crashed":0,' ;;
esac
out="$("$ESKIUC" test -j 3 --timeout 1 2>&1)"; code=$?
out="${out//$'\r'/}"   # Windows ends lines with CR LF
if [[ $code -eq 1 && "$out" == *"$crash_text"* && "$out" == *"FAIL bad (exit 3)"$'\n'"    bad output"* && "$out" == *"FAIL slow (timeout after "* &&
      "$out" == *"FAIL broken (build failed)"*"broken.esk:1:"* && "$out" == *"PASS good"* &&
      "$out" == *"1 passed, 4 failed ($crash_counts) in "*", 3 jobs"* ]]; then
    ok "test/statuses"
else
    bad "test/statuses" "exit $code: $out"
fi
out="$("$ESKIUC" test --json --timeout=1 -O1 2>/dev/null)"; code=$?
if [[ $code -eq 1 && "$(grep -c '^{"type":"test",' <<<"$out")" -eq 5 &&
      "$out" == *'"name":"crash","source":"'*'tests/crash.esk",'"$crash_json"* &&
      "$out" == *'"name":"bad",'*'"status":"fail","exit_code":3,"signal":null,"build_ms":'* &&
      "$out" == *'"name":"broken",'*'"status":"build-failed","exit_code":1,'*'"run_ms":null,'* &&
      "$out" == *'"name":"slow",'*'"status":"timeout",'* &&
      "$(tail -1 <<<"$out")" == '{"type":"summary","total":5,"passed":1,"failed":4,"build_failed":1,'"$crash_summary"'"duration_ms":'* ]]; then
    ok "test/json"
else
    bad "test/json" "exit $code: $out"
fi
out="$("$ESKIUC" test goo 'b[a]d' tests/crash.esk -O2 2>&1)"; code=$?
if [[ $code -eq 1 && "$out" == *"PASS good"* && "$out" == *"FAIL bad (exit 3)"* && "$out" == *"FAIL crash"* &&
      "$out" != *slow* && "$out" != *broken* ]]; then
    ok "test/filter"
else
    bad "test/filter" "exit $code: $out"
fi
out="$("$ESKIUC" test good 2>&1)"; code=$?
if [[ $code -eq 0 && "$out" == *"1 passed, 0 failed"* ]]; then ok "test/all-pass"; else bad "test/all-pass" "exit $code: $out"; fi
err="$("$ESKIUC" test zzz 2>&1)"; code=$?
if [[ $code -eq 1 && "$err" == "error: no test in tests matches 'zzz'" ]]; then ok "test/no-match"; else bad "test/no-match" "exit $code: $err"; fi
for args in "-j 0" "--timeout x" "--frob" "-j"; do
    err="$("$ESKIUC" test $args 2>&1)"; code=$?
    if [[ $code -eq 2 && "$err" == "error: test: "*"(see 'eskiuc test --help')" ]]; then ok "test/usage$args"
    else bad "test/usage$args" "exit $code: $err"; fi
done
rm tests/bad.esk tests/crash.esk tests/slow.esk tests/broken.esk

# ---- unknown package --------------------------------------------------------
printf 'import <io>;\nimport <nope/x>;\nint main() { return 0; }\n' > "$work/app/src/unknown.esk"
err="$("$ESKIUC" src/unknown.esk --test-typechecker 2>&1)"; code=$?
want="src/unknown.esk:2:8: unknown package 'nope' (not in eskiu.toml)"
if [[ $code -ne 0 && "$err" == *"$want"* ]]; then ok "error/unknown-package"; else bad "error/unknown-package" "$err"; fi
printf 'import <nopkg>;\nint main() { return 0; }\n' > "$work/app/src/unknown2.esk"
err="$("$ESKIUC" src/unknown2.esk -o "$work/u2" 2>&1)"
if [[ "$err" == *"src/unknown2.esk:1:8: unknown package 'nopkg' (not in eskiu.toml)"* ]]; then
    ok "error/unknown-package-bare"
else
    bad "error/unknown-package-bare" "$err"
fi

# ---- fetch: a lock pins the commit until eskiuc fetch ------------------------
old_mid="$(awk -F'\t' '$1 == "mid" { print $5 }' eskiu.lock)"
printf 'int mid_value() { return 99; }\n' > "$work/src/mid/lib.esk"
commit_repo "$work/src/mid" ""
"$ESKIUC" build > /dev/null 2>&1
if [[ "$(build/app)" == "42 7 10 3 0" ]]; then ok "lock/pins"; else bad "lock/pins" "got $(build/app)"; fi
"$ESKIUC" fetch > "$work/fetch.out" 2>&1
new_mid="$(awk -F'\t' '$1 == "mid" { print $5 }' eskiu.lock)"
"$ESKIUC" build > /dev/null 2>&1
if [[ "$old_mid" != "$new_mid" && "$(build/app)" == "99 7 10 3 0" ]]; then
    ok "fetch/updates"
else
    bad "fetch/updates" "$(cat "$work/fetch.out")"
fi

# ---- lock reuse: no git access when the lock and the checkouts match --------
mv "$work/src" "$work/src.moved"
rm -rf build
if "$ESKIUC" build > "$work/reuse.out" 2>&1 && ! grep -q fetching "$work/reuse.out" && [[ -x build/app ]]; then
    ok "lock/reuse"
else
    bad "lock/reuse" "$(cat "$work/reuse.out")"
fi
mv "$work/src.moved" "$work/src"

# ---- a new resolution of HEAD or a branch fetches first ----------------------
# A mirror left by an earlier run must not answer with the commit it had then.
mkdir -p "$work/src/solo"
printf '[package]\nname = "solo"\nversion = "0.1.0"\n' > "$work/src/solo/eskiu.toml"
printf 'int solo_value() { return 1; }\n' > "$work/src/solo/solo.esk"
commit_repo "$work/src/solo" ""
for project in first second; do
    mkdir -p "$work/$project/src"
    printf '[package]\nname = "%s"\nversion = "0.1.0"\nmain = "src/main.esk"\n\n[deps]\nsolo = { git = "file://%s/src/solo" }\n' \
        "$project" "$work" > "$work/$project/eskiu.toml"
    printf 'import <solo>;\nint main() { return solo_value(); }\n' > "$work/$project/src/main.esk"
    (cd "$work/$project" && "$ESKIUC" build > /dev/null 2>&1)
    if [[ $project == first ]]; then
        printf 'int solo_value() { return 2; }\n' > "$work/src/solo/solo.esk"
        commit_repo "$work/src/solo" ""
    fi
done
head_solo="$(git -C "$work/src/solo" rev-parse HEAD)"
got_solo="$(awk -F'\t' '$1 == "solo" { print $5 }' "$work/second/eskiu.lock")"
if [[ "$got_solo" == "$head_solo" ]]; then ok "resolve/head-fetches"; else bad "resolve/head-fetches" "got $got_solo, want $head_solo"; fi

# ---- fetch follows what the remote has now -------------------------------------
# The default branch renamed, a branch replaced by one under its name, a deleted tag.
git -C "$work/src/solo" branch -q d
git -C "$work/src/solo" tag gone
(cd "$work/second" && "$ESKIUC" fetch > /dev/null 2>&1)
git -C "$work/src/solo" checkout -q -b trunk
git -C "$work/src/solo" branch -q -D main
git -C "$work/src/solo" branch -q -D d
git -C "$work/src/solo" branch -q d/x
git -C "$work/src/solo" tag -d gone > /dev/null
printf 'int solo_value() { return 3; }\n' > "$work/src/solo/solo.esk"
commit_repo "$work/src/solo" ""
err="$(cd "$work/second" && "$ESKIUC" fetch 2>&1)"
head_solo="$(git -C "$work/src/solo" rev-parse HEAD)"
got_solo="$(awk -F'\t' '$1 == "solo" { print $5 }' "$work/second/eskiu.lock")"
if [[ "$got_solo" == "$head_solo" ]]; then ok "fetch/default-branch"; else bad "fetch/default-branch" "got $got_solo, want $head_solo: $err"; fi
err="$(cd "$work/second" && "$ESKIUC" add solo --git "file://$work/src/solo" --rev gone 2>&1)"
if [[ "$err" == *"rev 'gone' not found"* ]]; then ok "fetch/deleted-tag"; else bad "fetch/deleted-tag" "$err"; fi

# ---- errors ------------------------------------------------------------------
cp eskiu.toml "$work/toml.bak"
err="$("$ESKIUC" add bogus --git "file://$work/src/leaf" --rev nosuch 2>&1)"; code=$?
if [[ $code -ne 0 && "$err" == *"rev 'nosuch' not found in file://$work/src/leaf (package 'bogus')"* ]] &&
        cmp -s eskiu.toml "$work/toml.bak"; then
    ok "error/rev-not-found"
else
    bad "error/rev-not-found" "$err"
fi
err="$("$ESKIUC" add gone --git "file://$work/missing-repo" 2>&1)"; code=$?
if [[ $code -ne 0 && "$err" == *"could not clone file://$work/missing-repo (package 'gone')"* ]]; then
    ok "error/clone"
else
    bad "error/clone" "$err"
fi
# Two requirers of one package at different commits.
"$ESKIUC" add leaf --git "file://$work/src/leaf" --rev main > /dev/null 2>&1
(cd "$work/src/leaf" && printf '// v2\n' >> src/core.esk && git commit -qam v2)
"$ESKIUC" add leaf --git "file://$work/src/leaf" --rev main > /dev/null 2>&1
err="$("$ESKIUC" fetch 2>&1)"; code=$?
if [[ $code -ne 0 && "$err" == *"package 'leaf' is required twice with different sources: commit "*" by 'app' and commit "*" by 'mid'"* ]]; then
    ok "error/conflict"
else
    bad "error/conflict" "$err"
fi
cp "$work/toml.bak" eskiu.toml
"$ESKIUC" fetch > /dev/null 2>&1
printf '[package]\nname = "app"\n\n[deps]\nx = { git = "u", rev = }\n' > eskiu.toml
err="$("$ESKIUC" build 2>&1)"; code=$?
if [[ $code -ne 0 && "$err" == "error: eskiu.toml:5: expected a string value for 'rev'" ]]; then
    ok "error/bad-toml"
else
    bad "error/bad-toml" "$err"
fi
# A tab or newline in a dependency's path could forge an eskiu.lock entry.
mkdir -p "$work/ctl"$'\n'"leaf"$'\t'"git"
cp eskiu.lock "$work/lock.bak"
printf '[package]\nname = "app"\n\n[deps]\nx = { path = "%s/ctl\\nleaf\\tgit" }\n' "$work" > eskiu.toml
err="$("$ESKIUC" fetch 2>&1)"; code=$?
if [[ $code -ne 0 && "$err" == "error: eskiu.toml:5: dependency 'x': path may not hold a control character (tab, newline, ...)" ]] &&
        cmp -s eskiu.lock "$work/lock.bak"; then
    ok "error/control-char"
else
    bad "error/control-char" "$err"
fi
cp "$work/toml.bak" eskiu.toml
mkdir -p "$work/nogit/bin"
ln -s "$ESKIUC" "$work/nogit/bin/eskiuc"
rm -rf "$ESKIU_HOME"
# A Windows eskiuc.exe loads DLLs (libLLVM) from PATH: keep its directory and MinGW's.
nogit_path="$work/nogit/bin"
case "$ESKIUC" in *.exe) nogit_path="$nogit_path:$(dirname "$ESKIUC"):${MINGW_PREFIX:-/mingw64}/bin" ;; esac
if PATH="$nogit_path" command -v git > /dev/null 2>&1; then
    echo "skip error/no-git (git is next to the compiler's DLLs)"
else
    err="$(PATH="$nogit_path" eskiuc build 2>&1)"; code=$?
    if [[ $code -ne 0 && "$err" == *"git not found on PATH (needed to fetch package '"* ]]; then
        ok "error/no-git"
    else
        bad "error/no-git" "$err"
    fi
fi
"$ESKIUC" build > /dev/null 2>&1

# ---- outside a package, `eskiuc run file.esk` is unchanged -------------------
printf 'int main() { return 5; }\n' > "$work/plain.esk"
(cd "$work" && "$ESKIUC" run plain.esk > /dev/null 2>&1); code=$?
if [[ $code -eq 5 ]]; then ok "run/script-outside"; else bad "run/script-outside" "exit $code"; fi
(cd "$work/app" && "$ESKIUC" run "$work/plain.esk" > /dev/null 2>&1); code=$?
if [[ $code -eq 5 ]]; then ok "run/script-inside"; else bad "run/script-inside" "exit $code"; fi

# ---- the self-hosted compiler resolves the same imports ---------------------
if [[ -x "$ESK" ]]; then
    if "$ESK" src/main.esk -o "$work/esk_app" > "$work/esk.out" 2>&1 &&
            [[ "$("$work/esk_app" x)" == "99 7 10 3 1" ]]; then
        ok "selfhost/build"
    else
        bad "selfhost/build" "$(head -5 "$work/esk.out")"
    fi
    for f in unknown unknown2; do
        a="$("$ESKIUC" "src/$f.esk" --test-typechecker 2>&1 | grep '^error:')"
        b="$("$ESK" "src/$f.esk" --test-typechecker 2>&1 | grep '^error:')"
        if [[ -n "$a" && "$a" == "$b" ]]; then ok "selfhost/$f"; else bad "selfhost/$f" "'$a' vs '$b'"; fi
    done
else
    echo "skip selfhost packages: $ESK not found"
fi

# ---- a native library from a prebuilt archive ([native.NAME]) ---------------
# A C library in a .tgz reached through file://, declared for this host's platform:
# the build that links it fetches and checks it, the program links and runs with no -L, a
# second build reuses the cache, a direct compile in the package fetches it too, a program
# that does not link it fetches nothing, and a wrong sha256 or an unknown platform is
# refused.
os="$(uname -s)"; arch="$(uname -m)"
case "$os" in Darwin) plat=macos ;; Linux) plat=linux ;; MINGW*|MSYS*) plat=windows ;; *) plat="" ;; esac
case "$arch" in arm64|aarch64) plat="$plat-arm64" ;; x86_64|amd64) plat="$plat-x86_64" ;; *) plat="" ;; esac
cc_prog="${CC:-cc}"; cc_prog="${cc_prog%% *}"
if [[ -n "$plat" && "$plat" != -* ]] && command -v "$cc_prog" > /dev/null 2>&1 && command -v curl > /dev/null 2>&1; then
    mkdir -p "$work/natsrc/natlib/lib" "$work/nat/src"
    printf 'int nat_value(void) { return 41; }\n' > "$work/natsrc/nat.c"
    case "$plat" in
        macos-*)   "$cc_prog" -shared -o "$work/natsrc/natlib/lib/libnat.dylib" -install_name @rpath/libnat.dylib "$work/natsrc/nat.c" ;;
        windows-*) "$cc_prog" -shared -o "$work/natsrc/natlib/lib/nat.dll" "$work/natsrc/nat.c" ;;
        *)         "$cc_prog" -shared -fPIC -o "$work/natsrc/natlib/lib/libnat.so" "$work/natsrc/nat.c" ;;
    esac
    (cd "$work/natsrc" && tar -czf natlib.tgz natlib)
    if command -v sha256sum > /dev/null 2>&1; then sum="$(sha256sum "$work/natsrc/natlib.tgz" | cut -d' ' -f1)"
    else sum="$(shasum -a 256 "$work/natsrc/natlib.tgz" | cut -d' ' -f1)"; fi
    natfile="$work/natsrc/natlib.tgz"
    if command -v cygpath > /dev/null 2>&1; then natfile="/$(cygpath -m "$natfile")"; fi
    printf '[package]\nname = "nat"\n\n[native.nat]\n%s = { url = "file://%s", sha256 = "%s", lib = "natlib/lib" }\n' \
        "$plat" "$natfile" "$sum" > "$work/nat/eskiu.toml"
    printf 'import <io>;\n#pragma link("nat")\nextern int nat_value();\nint main() { printf("%%d\\n", nat_value()); return 0; }\n' \
        > "$work/nat/src/main.esk"
    out="$(cd "$work/nat" && "$ESKIUC" run 2>&1)"
    if [[ "$out" == *"fetching nat for nat from file://"* && "$out" == *"41" ]]; then ok "native/fetch-link-run"; else bad "native/fetch-link-run" "$out"; fi
    mv "$work/natsrc/natlib.tgz" "$work/natsrc/natlib.tgz.away"
    out="$(cd "$work/nat" && "$ESKIUC" run 2>&1)"
    if [[ "$out" == "41" ]]; then ok "native/cache"; else bad "native/cache" "$out"; fi
    out="$(cd "$work/nat" && "$ESKIUC" src/main.esk -o "$work/nat_direct" 2>&1 && "$work/nat_direct")"
    if [[ "$out" == "41" ]]; then ok "native/direct-compile"; else bad "native/direct-compile" "$out"; fi
    mv "$work/natsrc/natlib.tgz.away" "$work/natsrc/natlib.tgz"
    rm -rf "$ESKIU_HOME/native"
    printf 'int main() { return 3; }\n' > "$work/nat/src/other.esk"
    (cd "$work/nat" && "$ESKIUC" src/other.esk -o "$work/nat_other" > /dev/null 2>&1)
    if [[ ! -d "$ESKIU_HOME/native" ]]; then ok "native/unused-not-fetched"; else bad "native/unused-not-fetched" "fetched"; fi
    out="$(cd "$work/nat" && "$ESKIUC" src/main.esk -o "$work/nat_direct" 2>&1 && "$work/nat_direct")"
    if [[ "$out" == *"fetching nat for nat from file://"* && "$out" == *"41" ]]; then
        ok "native/direct-fetch"
    else
        bad "native/direct-fetch" "$out"
    fi
    # The self-hosted compiler fetches, checks, links and caches the same archive.
    if [[ -x "$ESK" ]]; then
        rm -rf "$ESKIU_HOME/native"
        out="$(cd "$work/nat" && "$ESK" src/main.esk -o "$work/nat_esk" 2>&1 && "$work/nat_esk")"
        if [[ "$out" == *"fetching nat for nat from file://"* && "$out" == *"41" ]]; then ok "selfhost/native-fetch"; else bad "selfhost/native-fetch" "$out"; fi
        out="$(cd "$work/nat" && "$ESK" src/main.esk -o "$work/nat_esk" 2>&1 && "$work/nat_esk")"
        if [[ "$out" == "41" ]]; then ok "selfhost/native-cache"; else bad "selfhost/native-cache" "$out"; fi
        rm -rf "$ESKIU_HOME/native"
        (cd "$work/nat" && "$ESK" src/other.esk -o "$work/nat_other" > /dev/null 2>&1)
        if [[ ! -d "$ESKIU_HOME/native" ]]; then ok "selfhost/native-unused"; else bad "selfhost/native-unused" "fetched"; fi
    fi
    case "$plat" in
        macos-arm64)    tt="arm64-apple-macosx13.0" ;;
        macos-x86_64)   tt="x86_64-apple-macosx13.0" ;;
        linux-x86_64)   tt="x86_64-unknown-linux-gnu" ;;
        linux-arm64)    tt="aarch64-unknown-linux-gnu" ;;
        windows-x86_64) tt="x86_64-w64-mingw32" ;;
        windows-arm64)  tt="aarch64-w64-mingw32" ;;
    esac
    rm -rf "$ESKIU_HOME/native"
    out="$(cd "$work/nat" && "$ESKIUC" src/main.esk --target "$tt" -o "$work/nat_target" 2>&1 && "$work/nat_target" 2>&1)"; code=$?
    if [[ $code -eq 0 && "$out" == *"fetching nat for nat from file://"* && "$out" == *"41" ]]; then
        ok "native/target-triple"
    else
        bad "native/target-triple" "exit $code: $out ($(ls "$work" | tr '\n' ' '))"
    fi
    # ESKIU_SYSTEM_LIBS=nat: the system's libnat (found through LIBRARY_PATH, here one that
    # returns 42) is linked and the archive is not downloaded. A download that fails falls
    # back to it with a warning. Both compilers.
    case "$plat" in macos-*|linux-*)
        mkdir -p "$work/natsys"
        printf 'int nat_value(void) { return 42; }\n' > "$work/natsys/nat.c"
        case "$plat" in
            macos-*) "$cc_prog" -shared -o "$work/natsys/libnat.dylib" -install_name @rpath/libnat.dylib "$work/natsys/nat.c" ;;
            *)       "$cc_prog" -shared -fPIC -o "$work/natsys/libnat.so" "$work/natsys/nat.c" ;;
        esac
        for c in eskiuc esk; do
            comp="$ESKIUC"; [[ $c == esk ]] && comp="$ESK"
            [[ -x "$comp" ]] || continue
            rm -rf "$ESKIU_HOME/native"
            out="$(cd "$work/nat" && ESKIU_SYSTEM_LIBS=other,nat LIBRARY_PATH="$work/natsys" "$comp" src/main.esk -o "$work/nat_sys" 2>&1 && "$work/nat_sys")"
            if [[ "$out" == "42" && ! -d "$ESKIU_HOME/native" ]]; then ok "native/system-libs ($c)"; else bad "native/system-libs ($c)" "$out"; fi
            mv "$work/natsrc/natlib.tgz" "$work/natsrc/natlib.tgz.away"
            rm -rf "$ESKIU_HOME/native"
            out="$(cd "$work/nat" && LIBRARY_PATH="$work/natsys" "$comp" src/main.esk -o "$work/nat_fb" 2>&1 && "$work/nat_fb")"
            if [[ "$out" == *"warning: could not download the native library 'nat' of package 'nat' from file://"*"; linking the system's $work/natsys/libnat."*" instead"* && "$out" == *"42" ]]; then
                ok "native/offline-fallback ($c)"
            else
                bad "native/offline-fallback ($c)" "$out"
            fi
            out="$(cd "$work/nat" && LIBRARY_PATH="$work/none" "$comp" src/main.esk -o "$work/nat_fb" 2>&1)"; code=$?
            if [[ $code -ne 0 && "$out" == *"error: could not download the native library 'nat'"* ]]; then
                ok "native/offline-no-system ($c)"
            else
                bad "native/offline-no-system ($c)" "$out"
            fi
            mv "$work/natsrc/natlib.tgz.away" "$work/natsrc/natlib.tgz"
        done
        ;;
    esac
    # eskiuc doctor reports SDL3 as a build would get it: the package's [native.SDL3]
    # archive (to download, then cached), or with ESKIU_SYSTEM_LIBS=SDL3 the system's
    # library (here a file in LIBRARY_PATH).
    case "$plat" in macos-*|linux-*)
        sdlsum="1111111111111111111111111111111111111111111111111111111111111111"
        mkdir -p "$work/sdlpkg" "$work/sdlsys"
        printf '[package]\nname = "sdlpkg"\n\n[native.SDL3]\n%s = { url = "https://example.invalid/sdl3.tgz", sha256 = "%s" }\n' \
            "$plat" "$sdlsum" > "$work/sdlpkg/eskiu.toml"
        (cd "$work/sdlpkg" && ESKIU_SYSTEM_LIBS=SDL3 "$ESKIUC" fetch > /dev/null 2>&1)
        rm -rf "$ESKIU_HOME/native"
        out="$(cd "$work/sdlpkg" && "$ESKIUC" doctor 2>&1 | grep -A1 'SDL3 (gpu')"
        if [[ "$out" == *"ok       SDL3 (gpu, audio packages)  prebuilt archive of package 'sdlpkg', downloaded by the first build that links it"* &&
                "$out" == *"from https://example.invalid/sdl3.tgz"* ]]; then
            ok "doctor/sdl3-archive"
        else
            bad "doctor/sdl3-archive" "$out"
        fi
        mkdir -p "$ESKIU_HOME/native/$sdlsum/lib"
        out="$(cd "$work/sdlpkg" && "$ESKIUC" doctor 2>&1 | grep 'SDL3 (gpu')"
        if [[ "$out" == *"prebuilt archive of package 'sdlpkg' in $ESKIU_HOME/native/$sdlsum/lib"* ]]; then
            ok "doctor/sdl3-cached"
        else
            bad "doctor/sdl3-cached" "$out"
        fi
        rm -rf "$ESKIU_HOME/native"
        touch "$work/sdlsys/libSDL3.a"
        out="$(cd "$work/sdlpkg" && ESKIU_SYSTEM_LIBS=SDL3 LIBRARY_PATH="$work/sdlsys" "$ESKIUC" doctor 2>&1 | grep 'SDL3 (gpu')"
        if [[ "$out" == *"ok       SDL3 (gpu, audio packages)  system library $work/sdlsys/libSDL3.a"*"used in place of the package archive (ESKIU_SYSTEM_LIBS)"* ]]; then
            ok "doctor/sdl3-system"
        else
            bad "doctor/sdl3-system" "$out"
        fi
        ;;
    esac
    zeros="0000000000000000000000000000000000000000000000000000000000000000"
    sed "s/$sum/$zeros/" "$work/nat/eskiu.toml" > "$work/nat/toml.new" && mv "$work/nat/toml.new" "$work/nat/eskiu.toml"
    out="$(cd "$work/nat" && "$ESKIUC" build 2>&1)"; code=$?
    if [[ $code -ne 0 && "$out" == *"has sha256 $sum, not $zeros"* ]]; then ok "native/bad-sha256"; else bad "native/bad-sha256" "$out"; fi
    if [[ -x "$ESK" ]]; then
        rm -rf "$ESKIU_HOME/native"
        out="$(cd "$work/nat" && "$ESK" src/main.esk -o "$work/nat_esk" 2>&1)"; code=$?
        if [[ $code -ne 0 && "$out" == *"error: the native library 'nat' of package 'nat' from file://"*"has sha256 $sum, not $zeros"* ]]; then
            ok "selfhost/native-bad-sha256"
        else
            bad "selfhost/native-bad-sha256" "$out"
        fi
    fi
    # The checksum covers the archive, not what a symbolic link in it reaches: a library
    # directory that is a link, or a link in it leading out of the archive, is refused.
    natout="$(cd "$work/natsrc/natlib/lib" && ls)"
    mkdir -p "$work/natln1/natlib" "$work/natln2/natlib/lib"
    ln -s "$work/natsrc/natlib/lib" "$work/natln1/natlib/lib"
    ln -s "$work/natsrc/natlib/lib/$natout" "$work/natln2/natlib/lib/$natout"
    # MSYS's ln copies unless native symbolic links are enabled: nothing to check then
    [[ -L "$work/natln1/natlib/lib" ]] || echo "skip native/symlink-* (no symbolic links here)"
    for v in 1 2; do
        [[ -L "$work/natln1/natlib/lib" ]] || break
        (cd "$work/natln$v" && tar -czf natlib.tgz natlib)
        if command -v sha256sum > /dev/null 2>&1; then vsum="$(sha256sum "$work/natln$v/natlib.tgz" | cut -d' ' -f1)"
        else vsum="$(shasum -a 256 "$work/natln$v/natlib.tgz" | cut -d' ' -f1)"; fi
        vfile="$work/natln$v/natlib.tgz"
        if command -v cygpath > /dev/null 2>&1; then vfile="/$(cygpath -m "$vfile")"; fi
        printf '[package]\nname = "nat"\n\n[native.nat]\n%s = { url = "file://%s", sha256 = "%s", lib = "natlib/lib" }\n' \
            "$plat" "$vfile" "$vsum" > "$work/nat/eskiu.toml"
        if [[ $v == 1 ]]; then want="is not used: its directory 'natlib/lib' is a symbolic link"
        else want="is not used: the symbolic link 'natlib/lib/$natout' leads out of the archive"; fi
        for c in eskiuc esk; do
            comp="$ESKIUC"; [[ $c == esk ]] && comp="$ESK"
            [[ -x "$comp" ]] || continue
            rm -rf "$ESKIU_HOME/native"
            out="$(cd "$work/nat" && "$comp" src/main.esk -o "$work/nat_ln" 2>&1)"; code=$?
            if [[ $code -ne 0 && "$out" == *"error: the native library 'nat' of package 'nat' $want"* &&
                    -z "$(ls "$ESKIU_HOME/native" 2>/dev/null)" ]]; then
                ok "native/symlink-$v ($c)"
            else
                bad "native/symlink-$v ($c)" "exit $code: $out"
            fi
        done
    done
    printf '[package]\nname = "nat"\n\n[native.nat]\nmacos = { url = "x", sha256 = "y" }\n' > "$work/nat/eskiu.toml"
    out="$(cd "$work/nat" && "$ESKIUC" build 2>&1)"; code=$?
    if [[ $code -ne 0 && "$out" == "error: eskiu.toml:5: unknown platform 'macos' in [native.nat] (macos-arm64, macos-x86_64, linux-x86_64, linux-arm64, windows-x86_64, windows-arm64, ios-arm64, ios-arm64-simulator, ios-x86_64-simulator, android-arm64, android-x86_64, wasm32)" ]]; then
        ok "native/bad-platform"
    else
        bad "native/bad-platform" "$out"
    fi
else
    echo "skip native libraries (no platform key, C compiler or curl)"
fi

# ---- [web] assets: copied next to the output of an emscripten build -----------
# webdep lists a file and a directory (the array spans lines); webapp depends on it. The
# manifest errors need no emcc; the copy does (skipped without it).
mkdir -p "$work/webdep/web/extra" "$work/webapp/src"
printf 'wasm' > "$work/webdep/web/thing.wasm"
printf 'x' > "$work/webdep/web/extra/a.txt"
printf 'int webdep_value() { return 7; }\n' > "$work/webdep/lib.esk"
cat > "$work/webdep/eskiu.toml" <<'EOF'
[package]
name = "webdep"

[web]
assets = [
    "web/thing.wasm",   # loaded by the page
    "web/extra",
]
EOF
printf '[package]\nname = "webapp"\n\n[deps]\nwebdep = { path = "../webdep" }\n' > "$work/webapp/eskiu.toml"
printf 'import <webdep/lib>;\nint main() { return webdep_value() - 7; }\n' > "$work/webapp/src/main.esk"
if (cd "$work/webapp" && "$ESKIUC" build > "$work/web.out" 2>&1); then ok "web/manifest"; else bad "web/manifest" "$(cat "$work/web.out")"; fi
if command -v emcc > /dev/null 2>&1; then
    for c in eskiuc esk; do
        comp="$ESKIUC"; [[ $c == esk ]] && comp="$ESK"
        [[ -x "$comp" ]] || continue
        rm -rf "$work/webapp/out" && mkdir -p "$work/webapp/out"
        # $CC would replace emcc as the linker (run.sh sets it).
        if (cd "$work/webapp" && unset CC && "$comp" src/main.esk --target wasm32-unknown-emscripten -o out/app.js > "$work/web.out" 2>&1) &&
                [[ "$(cat "$work/webapp/out/thing.wasm")" == "wasm" && -f "$work/webapp/out/extra/a.txt" ]]; then
            ok "web/assets-copied ($c)"
        else
            bad "web/assets-copied ($c)" "$(cat "$work/web.out"; ls "$work/webapp/out")"
        fi
    done
    # A symbolic link is not followed out of the package: an asset that is one (to a
    # file or a directory), or one inside an asset directory, is not copied.
    printf 'secret' > "$work/secret.txt"
    mkdir -p "$work/secretdir" && printf 'secret' > "$work/secretdir/s.txt"
    ln -s "$work/secret.txt" "$work/webdep/web/leak.txt"
    ln -s "$work/secretdir" "$work/webdep/web/leakdir"
    ln -s "$work/secret.txt" "$work/webdep/web/extra/inner.txt"
    printf '[package]\nname = "webdep"\n\n[web]\nassets = ["web/thing.wasm", "web/extra", "web/leak.txt", "web/leakdir"]\n' > "$work/webdep/eskiu.toml"
    for c in eskiuc esk; do
        comp="$ESKIUC"; [[ $c == esk ]] && comp="$ESK"
        [[ -x "$comp" ]] || continue
        rm -rf "$work/webapp/out" && mkdir -p "$work/webapp/out"
        if (cd "$work/webapp" && unset CC && "$comp" src/main.esk --target wasm32-unknown-emscripten -o out/app.js > "$work/web.out" 2>&1) &&
                [[ -f "$work/webapp/out/thing.wasm" && -f "$work/webapp/out/extra/a.txt" ]] &&
                [[ ! -e "$work/webapp/out/leak.txt" && ! -e "$work/webapp/out/leakdir" && ! -e "$work/webapp/out/extra/inner.txt" ]] &&
                grep -q "leak.txt of package 'webdep' is a symbolic link or leads out of the package; not copied" "$work/web.out" &&
                grep -q "symbolic link .*inner.txt is not copied" "$work/web.out"; then
            ok "web/symlinks-skipped ($c)"
        else
            bad "web/symlinks-skipped ($c)" "$(cat "$work/web.out"; ls -R "$work/webapp/out")"
        fi
    done
    # A manifest naming an asset outside the package contributes none of its assets.
    printf 'out' > "$work/outside.wasm"
    printf '[package]\nname = "webdep"\n\n[web]\nassets = ["web/thing.wasm", "../outside.wasm"]\n' > "$work/webdep/eskiu.toml"
    for c in eskiuc esk; do
        comp="$ESKIUC"; [[ $c == esk ]] && comp="$ESK"
        [[ -x "$comp" ]] || continue
        rm -rf "$work/webapp/out" && mkdir -p "$work/webapp/out"
        if (cd "$work/webapp" && unset CC && "$comp" src/main.esk --target wasm32-unknown-emscripten -o out/app.js > "$work/web.out" 2>&1) &&
                [[ -f "$work/webapp/out/app.js" && ! -e "$work/webapp/out/thing.wasm" && ! -e "$work/webapp/out/outside.wasm" ]]; then
            ok "web/outside-not-copied ($c)"
        else
            bad "web/outside-not-copied ($c)" "$(cat "$work/web.out"; ls "$work/webapp/out")"
        fi
    done
else
    echo "skip web/assets-copied: emcc not found"
fi
printf '[package]\nname = "webdep"\n\n[web]\nassets = "web/thing.wasm"\n' > "$work/webdep/eskiu.toml"
err="$(cd "$work/webdep" && "$ESKIUC" build 2>&1)"; code=$?
if [[ $code -ne 0 && "$err" == 'error: eskiu.toml:5: assets in [web] must be an array of paths: assets = ["web/app.wasm"]' ]]; then
    ok "web/not-an-array"
else
    bad "web/not-an-array" "$err"
fi
printf '[package]\nname = "webdep"\n\n[web]\nassets = ["../x.wasm"]\n' > "$work/webdep/eskiu.toml"
err="$(cd "$work/webdep" && "$ESKIUC" build 2>&1)"; code=$?
if [[ $code -ne 0 && "$err" == "error: eskiu.toml:5: web asset '../x.wasm' must be a path inside the package" ]]; then
    ok "web/outside-package"
else
    bad "web/outside-package" "$err"
fi

# ---- a path dependency is relative in the lock: the tree can move -----------
mkdir -p "$work/moved" && cp -R "$work/util" "$work/moved/util" && mkdir -p "$work/moved/app/src"
printf 'import <io>;\nimport <util/math>;\nint main() { printf("%%d\\n", util_twice(21)); return 0; }\n' > "$work/moved/app/src/main.esk"
printf '[package]\nname = "app"\nversion = "0.1.0"\n\n[deps]\nutil = { path = "../util" }\n' > "$work/moved/app/eskiu.toml"
(cd "$work/moved/app" && "$ESKIUC" build > /dev/null 2>&1)
mv "$work/moved" "$work/moved2"
if [[ "$(cd "$work/moved2/app" && "$ESKIUC" run 2>&1)" == "42" ]]; then
    ok "lock/relative-path"
else
    bad "lock/relative-path" "$(cd "$work/moved2/app" && "$ESKIUC" run 2>&1 | head -3)"
fi

# ---- eskiu.toml edited after the lock: a direct compile resolves it again ------
cp -R "$work/moved2/util" "$work/moved2/util3"
printf 'int util_twice(int x) { return x * 3; }\n' > "$work/moved2/util3/math.esk"
sed -i.bak 's|"../util"|"../util3"|' "$work/moved2/app/eskiu.toml"
if (cd "$work/moved2/app" && "$ESKIUC" src/main.esk -o "$work/relock" > /dev/null 2>&1) &&
        [[ "$("$work/relock")" == "63" ]] && grep -q "^util	path	../util3$" "$work/moved2/app/eskiu.lock"; then
    ok "lock/manifest-edited"
else
    bad "lock/manifest-edited" "$(cat "$work/moved2/app/eskiu.lock" 2>&1)"
fi

# ---- a name the program and a dependency both define: the note names the package ----
printf 'import <util/math>;\nint util_twice(int a, int b) { return a + b; }\nint main() { return 0; }\n' > "$work/moved2/app/src/clash.esk"
for c in eskiuc esk; do
    comp="$ESKIUC"; [[ $c == esk ]] && comp="$ESK"
    [[ -x "$comp" ]] || continue
    out="$(cd "$work/moved2/app" && "$comp" src/clash.esk --test-typechecker 2>&1)"
    if grep -q "^note: .*util3/math.esk:1:5: 'util_twice' is first defined here (in package 'util')$" <<<"$out"; then
        ok "clash/package-note ($c)"
    else
        bad "clash/package-note ($c)" "$out"
    fi
done

# ---- version tags are minimums ----------------------------------------------------
# num has v0.1.0, v0.2.0, v0.3.0 and v1.0.0 (num_value is the tag as a number); at v0.2.0 it
# asks for unit v0.2.0. one asks for num v0.1.0, two for v0.2.0, big for v1.0.0.
vsrc="$work/vers"; mkdir -p "$vsrc/unit" "$vsrc/num"
for v in 1 2; do
    printf 'int unit_value() { return %d; }\n' "$v" > "$vsrc/unit/lib.esk"
    commit_repo "$vsrc/unit" "v0.$v.0"
done
printf '[package]\nname = "num"\n[deps]\n' > "$vsrc/num/eskiu.toml"
for t in 0.1.0:10 0.2.0:20 0.3.0:30 1.0.0:100; do
    printf 'import <unit>;\nint num_value() { return %d + unit_value(); }\n' "${t#*:}" > "$vsrc/num/lib.esk"
    u=v0.1.0; [[ $t == 0.1.0:* ]] || u=v0.2.0
    printf '[package]\nname = "num"\n[deps]\nunit = { git = "file://%s", rev = "%s" }\n' "$vsrc/unit" "$u" > "$vsrc/num/eskiu.toml"
    commit_repo "$vsrc/num" "v${t%:*}"
done
user() {   # NAME REV: a package that asks for num at REV
    mkdir -p "$vsrc/$1"
    printf '[package]\nname = "%s"\n[deps]\nnum = { git = "file://%s", rev = "%s" }\n' "$1" "$vsrc/num" "$2" > "$vsrc/$1/eskiu.toml"
    printf 'import <num>;\nint %s_value() { return num_value(); }\n' "$1" > "$vsrc/$1/lib.esk"
    commit_repo "$vsrc/$1" v0.1.0
}
user one v0.1.0; user two v0.2.0; user big v1.0.0
user exact "$(git -C "$vsrc/num" rev-parse v0.1.0)"
vapp() {   # DEPS...: vapp/ with those lines in [deps]
    rm -rf "$work/vapp"; mkdir -p "$work/vapp/src"; cd "$work/vapp" || exit 2
    { printf '[package]\nname = "vapp"\n[deps]\n'; printf '%s\n' "$@"; } > eskiu.toml
    printf 'import <io>;\nimport <num>;\nint main() { printf("%%d\\n", num_value()); return 0; }\n' > src/main.esk
}
dep() { printf '%s = { git = "file://%s", rev = "%s" }' "$1" "$vsrc/$1" "$2"; }
locked() { awk -F'\t' -v n="$1" '$1 == n { print $4 }' eskiu.lock; }

vapp "$(dep one v0.1.0)" "$(dep two v0.1.0)"
out="$("$ESKIUC" run 2>"$work/err")"
if [[ "$out" == 22 && "$(locked num)" == v0.2.0 && "$(locked unit)" == v0.2.0 ]]; then ok "versions/highest"
else bad "versions/highest" "out '$out' $(cat "$work/err" eskiu.lock)"; fi

vapp "$(dep num v0.1.0)" "$(dep two v0.1.0)"
out="$("$ESKIUC" run 2>"$work/err")"
if [[ "$out" == 22 && "$(cat "$work/err")" == *"using num v0.2.0, asked for by 'two' (eskiu.toml has v0.1.0)"* ]]; then
    ok "versions/raised-direct"
else bad "versions/raised-direct" "out '$out' $(cat "$work/err")"; fi
# The raised lock is current: the next builds run no git and say nothing.
mv "$vsrc" "$vsrc.away"
err="$("$ESKIUC" build 2>&1 >/dev/null)"; code=$?
err2="$("$ESKIUC" src/main.esk -o "$work/vdirect" 2>&1 >/dev/null)"; code2=$?
mv "$vsrc.away" "$vsrc"
if [[ $code -eq 0 && -z "$err" && $code2 -eq 0 && -z "$err2" ]]; then ok "versions/lock-reused"
else bad "versions/lock-reused" "$err $err2"; fi
if [[ -x "$ESK" ]]; then
    if "$ESK" src/main.esk -o "$work/vesk" >/dev/null 2>"$work/err" && [[ "$("$work/vesk")" == 22 ]]; then
        ok "versions/lock-read (esk)"
    else bad "versions/lock-read (esk)" "$(cat "$work/err")"; fi
fi
out="$("$ESKIUC" deps 2>&1)"
want=$'vapp\n  num v0.2.0 (asks for v0.1.0)\n    unit v0.2.0\n  two v0.1.0\n    num v0.2.0 (listed above)'
if [[ "$out" == "$want" ]]; then ok "versions/deps"; else bad "versions/deps" "$out"; fi
# Dropping the package that asked for more goes back down.
if "$ESKIUC" remove two >/dev/null 2>&1 && [[ "$(locked num)" == v0.1.0 && -z "$(locked two)" ]]; then ok "remove"
else bad "remove" "$(cat eskiu.toml eskiu.lock)"; fi
err="$("$ESKIUC" remove two 2>&1)"; code=$?
if [[ $code -eq 1 && "$err" == "error: 'two' is not in [deps] of eskiu.toml" ]]; then ok "remove/unknown"; else bad "remove/unknown" "$err"; fi

out="$("$ESKIUC" update --check 2>/dev/null)"; code=$?
want=$'num v0.1.0 -> v0.3.0\nnum v1.0.0 is a new major version: change eskiu.toml to use it'
if [[ $code -eq 1 && "$out" == "$want" && "$(locked num)" == v0.1.0 ]]; then ok "update/check"; else bad "update/check" "$code $out"; fi
if "$ESKIUC" update num >/dev/null 2>&1 && [[ "$(locked num)" == v0.3.0 ]] && grep -q 'rev = "v0.3.0"' eskiu.toml &&
        "$ESKIUC" update --check >/dev/null 2>&1; then ok "update"
else bad "update" "$(cat eskiu.toml eskiu.lock)"; fi

vapp "$(dep one v0.1.0)" "$(dep big v0.1.0)"
err="$("$ESKIUC" build 2>&1)"; code=$?
if [[ $code -eq 1 && "$err" == *"package 'num' is required in two major versions: v0.1.0 by 'one' and v1.0.0 by 'big'"* ]]; then
    ok "versions/major-conflict"
else bad "versions/major-conflict" "$err"; fi
vapp "$(dep exact v0.1.0)" "$(dep two v0.1.0)"
err="$("$ESKIUC" build 2>&1)"; code=$?
if [[ $code -eq 1 && "$err" == *"package 'num' is required twice with different sources: commit "*" by 'exact' and v0.2.0, commit "*" by 'two'"* ]]; then
    ok "versions/exact-conflict"
else bad "versions/exact-conflict" "$err"; fi
# The root's local checkout stands for every request.
mkdir -p "$work/numlocal"; printf 'int num_value() { return 5; }\n' > "$work/numlocal/lib.esk"
vapp "$(dep one v0.1.0)" "$(dep big v0.1.0)" "num = { path = \"../numlocal\" }"
out="$("$ESKIUC" run 2>"$work/err")"
if [[ "$out" == 5 ]]; then ok "versions/root-path"; else bad "versions/root-path" "$out $(cat "$work/err")"; fi
# Two packages that raise each other settle instead of walking forever.
for p in ping pong; do mkdir -p "$vsrc/$p"; done
printf 'int pong_v() { return 1; }\n' > "$vsrc/pong/lib.esk"; printf 'int ping_v() { return 1; }\n' > "$vsrc/ping/lib.esk"
printf '[package]\nname = "ping"\n[deps]\n%s\n' "$(dep pong v0.2.0)" > "$vsrc/ping/eskiu.toml"; commit_repo "$vsrc/ping" v0.1.0
printf '[package]\nname = "ping"\n' > "$vsrc/ping/eskiu.toml"; commit_repo "$vsrc/ping" v0.2.0
printf '[package]\nname = "pong"\n[deps]\n%s\n' "$(dep ping v0.2.0)" > "$vsrc/pong/eskiu.toml"; commit_repo "$vsrc/pong" v0.2.0
vapp "$(dep ping v0.1.0)"
if "$ESKIUC" fetch >/dev/null 2>"$work/err" && [[ "$(locked ping)" == v0.2.0 ]]; then ok "versions/cycle"
else bad "versions/cycle" "$(cat "$work/err" eskiu.lock)"; fi

# ---- the index and the compiler a package needs --------------------------------------
mkdir -p "$work/index/packages"
printf 'name = "num"\ngit = "file://%s"\nkeywords = ["n"]\n' "$vsrc/num" > "$work/index/packages/num.toml"
commit_repo "$work/index" ""
export ESKIU_INDEX="file://$work/index"
vapp
if "$ESKIUC" add num > "$work/out" 2>"$work/err" && [[ "$(cat "$work/out")" == "added num (v1.0.0)" ]] &&
        grep -q "^num = { git = \"file://$vsrc/num\", rev = \"v1.0.0\" }$" eskiu.toml; then ok "add/index"
else bad "add/index" "$(cat "$work/out" "$work/err" eskiu.toml)"; fi
err="$("$ESKIUC" add nothere 2>&1)"; code=$?
if [[ $code -eq 1 && "$err" == *"package 'nothere' is not in the index ("*"); name its repository with --git URL" ]]; then
    ok "add/not-in-index"
else bad "add/not-in-index" "$err"; fi
printf '[package]\nname = "vapp"\neskiu = "99.1"\nlater = "x"\n' > eskiu.toml
err="$("$ESKIUC" build 2>&1)"; code=$?
if [[ $code -eq 1 && "$err" == "error: package 'vapp' needs Eskiu 99.1 or later (this is "*")" ]]; then ok "needs-compiler"
else bad "needs-compiler" "$err"; fi
printf '[package]\nname = "vapp"\neskiu = "0.1"\n' > eskiu.toml
if "$ESKIUC" deps >/dev/null 2>&1; then ok "needs-compiler/older"; else bad "needs-compiler/older" "refused"; fi
printf '[package]\nname = "vapp"\neskiu = "new"\n' > eskiu.toml
err="$("$ESKIUC" deps 2>&1)"
if [[ "$err" == *"eskiu.toml:3: eskiu must be a version: eskiu = \"0.19\"" ]]; then ok "needs-compiler/malformed"; else bad "needs-compiler/malformed" "$err"; fi

exit $fail
