"""Sign or verify a candidate's canonical SHA-256 manifest with OpenSSL 3."""
import argparse
import hashlib
from pathlib import Path
import subprocess
import tempfile


def manifest(path):
    digest = hashlib.sha256()
    with path.open("rb") as archive:
        for block in iter(lambda: archive.read(1024 * 1024), b""):
            digest.update(block)
    return f"{digest.hexdigest()}  {path.name}\n".encode("utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["sign", "verify"])
    parser.add_argument("archive", type=Path)
    parser.add_argument("public_key", type=Path, help="Independently trusted Ed25519 public key")
    parser.add_argument("--private-key", type=Path, help="Local Ed25519 PEM signing key")
    args = parser.parse_args()
    if (args.action == "sign") != bool(args.private_key):
        parser.error("--private-key is required only for signing")
    archive = args.archive
    if any(c in archive.name for c in "\r\n\\"):
        parser.error("Invalid archive name")
    checksum = Path(str(archive) + ".sha256")
    signature = Path(str(checksum) + ".sig")
    data = manifest(archive)
    if checksum.read_bytes() != data:
        raise SystemExit("Archive checksum or filename mismatch")
    with tempfile.TemporaryDirectory() as directory:
        msg = Path(directory) / "manifest"
        msg.write_bytes(data)
        cmd = ["openssl", "pkeyutl", "-rawin", "-in", msg]
        sig = signature
        if args.action == "sign":
            sig = Path(directory) / "signature"
            subprocess.run([*cmd, "-sign", "-inkey", args.private_key, "-out", sig], check=True)
        subprocess.run([*cmd, "-verify", "-pubin", "-inkey", args.public_key, "-sigfile", sig],
                       check=True)
        if args.action == "sign":
            # Never replace an existing signature, including through a symlink.
            with signature.open("xb") as output:
                output.write(sig.read_bytes())


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"Signature operation failed: {error}") from error
