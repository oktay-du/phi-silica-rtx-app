import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import app_control_v1 as runtime


class InstanceTests(unittest.TestCase):
    def test_exact_profile_and_duplicate(self):
        with tempfile.TemporaryDirectory() as tmp:
            site = Path(tmp).resolve()

            def metadata(name, version):
                folder = site / f"{name}-{version}.dist-info"
                folder.mkdir()
                (folder / "METADATA").write_text(
                    f"Name: {name}\nVersion: {version}\n", encoding="utf-8"
                )
                return folder

            (site / "torch").mkdir()
            (site / "torch/__init__.py").write_text(
                "raise AssertionError()", encoding="utf-8"
            )
            self.assertEqual(runtime.ai_profile(site), "torch-version")
            torch = metadata("torch", "2.17.0.dev20261228+cu135")
            self.assertEqual(runtime.ai_profile(site), "eligible")
            metadata("unsloth", "2024.8")
            self.assertEqual(runtime.ai_profile(site), "mixed-profile")
            (torch / "METADATA").write_text("Name: torch\nVersion: 2.14.1+cu132\n")
            metadata("unsloth_zoo", "2026.12.14")
            self.assertEqual(runtime.ai_profile(site), "training-profile")
            metadata("unsloth", "2026.12.17")
            self.assertEqual(runtime.ai_profile(site), "invalid-metadata")

    def test_pin_cannot_follow_a_copy(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            expected = root / "approved"
            duplicate = root / "duplicate"
            for folder in (expected, duplicate):
                (folder / "Scripts").mkdir(parents=True)
                (folder / "Scripts/python.exe").write_bytes(b"identical")
            self.assertEqual(
                runtime.pinned_root(
                    str(expected / "Scripts/python.exe"), str(expected)
                ),
                expected,
            )
            for pin in (None, "relative", str(duplicate)):
                with self.assertRaises(ValueError):
                    runtime.pinned_root(str(expected / "Scripts/python.exe"), pin)

    def test_private_fields_are_opt_in(self):
        with patch.dict(os.environ, {}, clear=True):
            self.assertFalse(runtime.local_instance()["matchesSelectedAI"])
            self.assertIn("prefix", runtime.local_instance())
            self.assertTrue(
                set(runtime.runtime_status()).isdisjoint(
                    {"executable", "baseExecutable", "prefix", "basePrefix"}
                )
            )
