import os
import tempfile
import unittest
from unittest.mock import patch

import agent


class Preferences(unittest.TestCase):
    def test_separate_preferences(self):
        with tempfile.TemporaryDirectory() as d, patch.dict(os.environ, LOCALAPPDATA=d):
            api = agent.build()
            api.call("appearance.matrix-set", {"enabled": False, "confirm": True})
            api.call(
                "appearance.accessibility-set",
                {"zoom": 175, "reduce": True, "contrast": False, "confirm": True},
            )
            self.assertEqual(api.call("appearance.accessibility", {})["zoom"], 175)
            self.assertFalse(api.call("appearance.matrix", {})["enabled"])

    def test_snapshot_preview_never_applies(self):
        with patch.object(agent, "invoke") as invoke:
            agent.build().call("system.restore-preview", {"group": "Services"})
            invoke.assert_called_once_with(
                "RestoreSnapshot",
                SnapshotName="",
                RestoreGroup="Services",
                PreviewOnly=True,
            )

    def test_compare_uses_both_backends(self):
        with patch.object(agent, "invoke", return_value={"output": "test"}):
            rows = agent.build().call(
                "models.compare", {"prompt": "hello", "device": "cpu", "confirm": True}
            )
            self.assertEqual([r["backend"] for r in rows], ["Phi3", "Phi4"])
