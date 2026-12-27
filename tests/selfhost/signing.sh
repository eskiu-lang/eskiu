#!/usr/bin/env bash
# Offline rehearsal. Keys, certificates and signed copies stay in a temporary directory.
set -euo pipefail
umask 077
[[ $# -gt 0 ]] || { echo "usage: $0 ARCHIVE..." >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tool="$(dirname "$0")/../../packaging/candidate_signature.py"
for key in test other; do
    openssl genpkey -algorithm Ed25519 -out "$work/$key.pem"
    openssl pkey -in "$work/$key.pem" -pubout -out "$work/$key.pub"
done
reject() {
    if python3 "$tool" verify "$1" "$2" >"$work/error" 2>&1; then
        echo "Unexpected signature acceptance" >&2
        exit 1
    fi
}
for source in "$@"; do
    name=$(basename "$source")
    file="$work/$name"
    cp "$source" "$file"
    cp "$source.sha256" "$file.sha256"
    python3 "$tool" sign "$file" "$work/test.pub" --private-key "$work/test.pem"
    python3 "$tool" verify "$file" "$work/test.pub"
    reject "$file" "$work/other.pub"
    printf x >>"$file"
    reject "$file" "$work/test.pub"
    # Even a replacement checksum matching the modified archive must fail.
    (cd "$work" && openssl dgst -sha256 -r "$name" | awk -v n="$name" '{print $1 "  " n}') >"$file.sha256"
    reject "$file" "$work/test.pub"
    grep -q 'Signature Verification Failure' "$work/error"
    echo "ok  detached signature, wrong key and modified archive: $name"
    if [[ "$name" == *.zip && ${ESKIU_TEST_AUTHENTICODE:-0} == 1 ]]; then
        unzip -p "$source" bin/eskiuc.exe >"$work/unsigned.exe"
        openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days 1 \
            -subj '/CN=Eskiu temporary test only' -addext extendedKeyUsage=codeSigning \
            -keyout "$work/code.key" -out "$work/code.crt" 2>"$work/key.log"
        osslsigncode sign -certs "$work/code.crt" -key "$work/code.key" -h sha256 \
            -in "$work/unsigned.exe" -out "$work/signed.exe"
        osslsigncode verify -CAfile "$work/code.crt" -in "$work/signed.exe" >"$work/verify.log"
        python3 - "$work/signed.exe" <<'PY'
import sys
with open(sys.argv[1], "r+b") as exe:
    exe.seek(4096)
    byte = exe.read(1)[0]
    exe.seek(4096)
    exe.write(bytes([byte ^ 1]))
PY
        if osslsigncode verify -CAfile "$work/code.crt" -in "$work/signed.exe" >"$work/tamper.log" 2>&1; then
            exit 1
        fi
        echo 'ok  temporary Authenticode signature and modified PE rejection'
    fi
done
