import json
import os
import unittest
from unittest.mock import patch

import agent


class PhiAgentTests(unittest.TestCase):
    def test_contract(self):
        api = agent.build()
        self.assertEqual(len(api.listing()), 29)
        api.call("ui.navigate", {"route": "models"})
        self.assertEqual(api.call("ui.back", {})["route"], "home")
        with self.assertRaises(ValueError):
            api.call(
                "models.ask",
                {"backend": "Auto", "prompt": "test", "confirm": True, "Yes": True},
            )
        with patch.dict(os.environ, PHI_ALLOW=""), self.assertRaises(ValueError):
            api.call(
                "text.run",
                {"operation": "table", "prompt": "test", "confirm": True},
                True,
            )

    def test_text_adapter(self):
        with patch.object(agent, "invoke") as invoke:
            agent.build().call(
                "text.run",
                {
                    "operation": "context",
                    "prompt": "a",
                    "followup": "b",
                    "confirm": True,
                },
            )
            invoke.assert_called_once_with(
                "Text", Operation="context", Prompt="a", Schema=None, FollowUp="b"
            )

    def test_chat_is_loopback_only(self):
        with patch("http.client.HTTPConnection") as conn:
            conn.return_value.getresponse.return_value.status = 200
            conn.return_value.getresponse.return_value.read.return_value = json.dumps(
                {"choices": [{"message": {"content": "test"}}]}
            )
            result = agent.build().call("models.chat", {"prompt": "x", "confirm": True})
            self.assertEqual(result["answer"], "test")
            conn.assert_called_once_with("127.0.0.1", 8080, timeout=180)

    def test_mcp(self):
        api = agent.build()
        req = {"jsonrpc": "2.0", "method": "tools/list", "id": 7}
        self.assertIn(
            "phi_media__run", [t["name"] for t in api.respond(req)["result"]["tools"]]
        )
        response = api.respond(
            dict(req, method="tools/call", params={"name": "phi_ui__back"})
        )
        self.assertFalse(response["result"]["isError"])


class ProviderEvidenceTests(unittest.TestCase):
    def test_sdk_is_not_cli_or_inference(self):
        with (
            patch("importlib.util.find_spec", return_value=object()) as check,
            patch("subprocess.run") as run,
        ):
            status = agent.build().call("providers.status", {})
            check.assert_called_once_with("foundry_local_sdk")
            self.assertTrue(status["optional"]["foundry_local_sdk"])
            self.assertEqual(status["optional"]["foundryCLI"], "not tested")
            self.assertEqual(status["generation"], "not tested")
            self.assertNotIn("Windows", status["providers"])
            run.assert_not_called()
