import os
import unittest
from unittest.mock import patch

import agent


class DesktopContract(unittest.TestCase):
    def test_setup_guard(self):
        api = agent.build()
        with (
            patch.dict(os.environ, PHI_ALLOW=""),
            patch.object(agent, "invoke") as invoke,
        ):
            for key, args in [
                ("system.setup", {"components": "Phi3"}),
                ("system.apps", {}),
                ("models.open", {"backend": "Auto"}),
                ("system.restore", {}),
            ]:
                with self.assertRaises(ValueError):
                    api.call(key, args)
                with self.assertRaises(ValueError):
                    api.call(key, dict(args, confirm=True), True)
            with self.assertRaises(ValueError):
                api.call(
                    "system.setup", {"components": "Phi3,invalid", "confirm": True}
                )
            invoke.assert_not_called()
            api.call("system.setup", {"components": "Phi3,Media", "confirm": True})
            invoke.assert_called_once_with("Setup", Components="Phi3,Media", Yes=True)

    def test_empty_diagnostics(self):
        with patch("agent.subprocess.run") as run:
            run.return_value.returncode = 0
            run.return_value.stdout = ""
            with self.assertRaisesRegex(RuntimeError, "No diagnostic"):
                agent.invoke("Check")
