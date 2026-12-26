"""Negative cases for the repository checks. Run via unittest discovery under scripts/."""

import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import verify_architecture as rules


class ArchitectureTests(unittest.TestCase):
    def test_dependency_direction_and_platform_edges(self):
        packages = {name: {"name": name, "dependencies": []} for name in rules.ALLOWED}
        members = list(packages.values())
        self.assertEqual(rules.check_packages(members), [])
        packages["lumasway-app"]["dependencies"] = [
            {"name": "lumasway-ai", "rename": "other", "kind": "build"},
            {"name": "external", "target": 'cfg(target_os = "windows")'},
        ]
        packages["lumasway-store"]["dependencies"] = [{"name": "lumasway-cli", "optional": True}]
        packages["lumasway-ffi"]["dependencies"] = [{"name": "lumasway-cli"}]
        errors = rules.check_packages(members)
        self.assertEqual(len(errors), 4)
        self.assertIn("forbidden dependency lumasway-app -> lumasway-ai", errors)
        self.assertIn("forbidden dependency lumasway-store -> lumasway-cli", errors)
        self.assertIn("forbidden dependency lumasway-ffi -> lumasway-cli", errors)

    def test_view_using_raw_ffi_and_cross_app_source_are_rejected(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(rules, "ROOT", Path(folder).resolve()):
            root = rules.ROOT
            shared = root / "Apps/Apple/Shared"
            (shared / "Views").mkdir(parents=True)
            mac = root / "Apps/Mac/Sources/LumaSwayCore"
            mac.mkdir(parents=True)
            (mac / "Shared").symlink_to(shared, target_is_directory=True)
            ios = root / "Apps/iOS/project.yml"
            ios.parent.mkdir()
            ios.write_text("  - ../Apple/Shared\n")
            store = root / "distribution/mac-app-store/project.yml"
            store.parent.mkdir(parents=True)
            store.write_text("  - ../../Apps/Apple/Shared\n")
            self.assertEqual(rules.check_apple(), [])
            ios.write_text("  - ../Apple/Shared\n  - ../Mac/Sources\n")
            (shared / "Views/Editor.swift").write_text("import CLumaSway\n")
            self.assertEqual(len(rules.check_apple()), 2)

    def test_abi_detects_drift_in_both_directions(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(rules, "ROOT", Path(folder).resolve()):
            root = rules.ROOT
            ffi = root / "crates/lumasway-ffi"
            (ffi / "include").mkdir(parents=True)
            (ffi / "src").mkdir()
            header = ffi / "include/lumasway_ffi.h"
            header.write_text("void lumasway_old(void);\n")
            shim = root / "Apps/Mac/Sources/CLumaSway/include/lumasway_ffi.h"
            shim.parent.mkdir(parents=True)
            shim.write_text('#include "../../../../../crates/lumasway-ffi/include/lumasway_ffi.h"\n')
            (ffi / "src/lib.rs").write_text('pub unsafe extern "C" fn lumasway_new() {}\n')
            self.assertCountEqual(rules.check_abi(), [
                "C ABI symbol missing from Rust: lumasway_old",
                "C ABI symbol missing from header: lumasway_new",
            ])
