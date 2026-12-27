"""Portable regression checks. Apple command responses are fixtures, not attestations."""
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "packaging"))
import macos_notary as notary
import native_candidate as native

TEAM = "A123456789"
SIGNED = """CodeDirectory v=20500 flags=0x10000(runtime) hashes=12+2
Authority=Developer ID Application: Example (A123456789)
Timestamp=Jun 1, 2026 at 09:00:00
TeamIdentifier=A123456789
"""


class PlatformTests(unittest.TestCase):
    def test_headers(self):
        samples = {
            "linux-x86_64": b"\x7fELF\x02\x01" + bytes(12) + b"\x3e\0",
            "linux-aarch64": b"\x7fELF\x02\x01" + bytes(12) + b"\xb7\0",
            "windows-x86_64": b"MZ" + bytes(58) + struct.pack("<I", 64) + b"PE\0\0\x64\x86",
            "macos-arm64": struct.pack("<II", 0xfeedfacf, 0x0100000C),
            "macos-x86_64": struct.pack("<II", 0xfeedfacf, 0x01000007),
        }
        for platform, header in samples.items():
            native.check_header(platform, header)
            for wrong in set(native.TARGETS) - {platform}:
                with self.assertRaises(SystemExit):
                    native.check_header(wrong, header)

    def test_translation(self):
        with patch.object(sys, "platform", "darwin"), patch.object(native.platform, "machine", return_value="x86_64"), \
                patch.object(native.subprocess, "check_output", return_value="1\n"):
            with self.assertRaisesRegex(SystemExit, "Rosetta"):
                native.require_host("macos-x86_64")

    def test_identity(self):
        notary.check_signature(SIGNED, TEAM)
        notary.check_signature("Signature=adhoc", None)
        for bad in ("Signature=adhoc", SIGNED.replace(TEAM, "B123456789"),
                    SIGNED.replace("Application", "Installer"), SIGNED.replace("runtime", "none"),
                    SIGNED.replace("Timestamp=", "Signed Time=")):
            with self.assertRaises(ValueError):
                notary.check_signature(bad, TEAM)
        with self.assertRaises(ValueError):
            notary.check_signature(SIGNED, None)

    def test_dependencies(self):
        dep = "@executable_path/../lib/deps/libLLVM.dylib"

        def response(tool, *args):
            if tool == "codesign" and "-dv" in args:
                return SIGNED
            if tool == "otool" and "-L" in args:
                return f"image:\n\t{dep} (compatibility version 1.0.0)\n"
            return ""

        with tempfile.TemporaryDirectory() as work, patch.object(notary, "output", side_effect=response):
            root = Path(work) / "stage"
            for item in ("bin/eskiuc", "lib/eskiu/stdlib/result.esk", "lib/deps/libLLVM.dylib"):
                path = root / item
                path.parent.mkdir(parents=True)
                path.touch()
            self.assertEqual(notary.validate(root, "arm64", TEAM), 2)
            for dep in ("/opt/homebrew/lib/libLLVM.dylib", "@loader_path/missing.dylib"):
                with self.assertRaises(ValueError):
                    notary.validate(root, "arm64", TEAM)
            (root / "lib/deps/escape").symlink_to(work)
            with self.assertRaisesRegex(ValueError, "escapes"):
                notary.validate(root, "arm64", TEAM)


if __name__ == "__main__":
    unittest.main()
