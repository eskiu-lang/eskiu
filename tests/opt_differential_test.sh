#!/usr/bin/env bash
# Exercise the differential runner in isolation, without building the compiler.
set -eu
cd "$(dirname "$0")"
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
mkdir "$root/tests"
cp opt_differential.sh resolver.sh "$root/tests/"
cd "$root"
cat > compiler <<'DRIVER'
#!/usr/bin/env bash
set -eu
level=base
if [[ $1 == -O2 ]]; then level=opt; shift; fi
case "$1" in
    tests/both.esk|tests/$level.esk) echo "fixture failure at $level"; exit 1 ;;
esac
[[ $2 == -o ]]
printf '#!/bin/sh\necho %s\n' ok > "$3"
if [[ $1 == tests/diverge.esk ]]; then echo "echo $level" >> "$3"; fi
chmod +x "$3"
DRIVER
chmod +x compiler
export ESKIUC="$root/compiler"

check() {
    local status=0 log
    log=$(bash tests/opt_differential.sh 2>&1) || status=$?
    if [[ $status != "$1" || $log != *"$2"* ]]; then
        printf 'Expected exit %s containing %s, got %s\n%s\n' "$1" "$2" "$status" "$log" >&2
        exit 1
    fi
}
touch tests/both.esk
check 1 'no programs compared'
touch tests/pass.esk
check 0 '1/1 match (-O0 == -O2), 1 build-skipped'
for level in base opt; do
    touch "tests/$level.esk"
    check 1 "FAIL  $level  (build exit codes:"
    mv "tests/$level.esk" .
done
touch tests/diverge.esk
check 1 'FAIL  diverge  (-O0 and -O2 diverge)'
echo 'Optimization differential runner checks passed'
