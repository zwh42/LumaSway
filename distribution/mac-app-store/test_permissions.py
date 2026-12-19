"""Mac packaging regressions. No signing identity or Apple account required."""
from pathlib import Path
import subprocess
import tempfile
import unittest

from verify import app_modes, installer_modes, verify_permissions


class StorePermissions(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.app = self.root / "Payload/LumaSway.app"
        self.contents = self.app / "Contents"
        self.exe = self.contents / "MacOS/LumaSway"
        self.signature = self.contents / "_CodeSignature/CodeResources"
        self.profile = self.contents / "embedded.provisionprofile"
        for path in (self.exe, self.signature, self.profile):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.touch()
            path.chmod(0o755 if path == self.exe else 0o644)
        for path in (self.app, self.contents, self.exe.parent, self.signature.parent):
            path.chmod(0o755)

    def test_app(self):
        verify_permissions(app_modes(self.app))
        for path, mode in ((self.signature, 0o600), (self.profile, 0o640),
                           (self.contents, 0o744), (self.exe, 0o644)):
            with self.subTest(path=path):
                original = path.stat().st_mode
                path.chmod(mode)
                with self.assertRaisesRegex(SystemExit, "ITMS-90255") as error:
                    verify_permissions(app_modes(self.app))
                self.assertIn(f"{mode:04o} {path}", str(error.exception))
                path.chmod(original)

    def test_installer_modes_independent_of_extraction(self):
        bom = self.root / "Bom"
        self.profile.chmod(0o600)
        subprocess.run(["mkbom", self.app.parent, bom], check=True)
        self.profile.chmod(0o644)
        verify_permissions(app_modes(self.app))
        with self.assertRaisesRegex(SystemExit, "0600 .*embedded.provisionprofile"):
            verify_permissions(installer_modes(bom))
