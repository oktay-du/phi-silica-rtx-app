import importlib.metadata
import json
import unittest
from unittest.mock import patch

import app_control_v1 as runtime


class CapabilityContract(unittest.TestCase):
    def test_metadata_is_not_execution_or_consent(self):
        def fake(name):
            if name == "torch":
                return "2.17.0.dev20261228+cu135"
            if name == "unsloth":
                return "2024.8"
            if name == "triton-windows":
                return "3.9.0.post30"
            if name == "numpy":
                raise PermissionError("private-location")
            if name == "torchvision":
                return "1.2+private-location"
            raise importlib.metadata.PackageNotFoundError(name)

        with (
            patch.object(importlib.metadata, "version", side_effect=fake),
            patch("subprocess.Popen") as proc,
            patch("socket.socket.connect") as network,
        ):
            result = runtime.system_capabilities()
            proc.assert_not_called()
            network.assert_not_called()
        self.assertEqual(result["cuda"], "not-tested")
        self.assertEqual(result["workerJit"], "not-tested")
        self.assertEqual(result["gpuPermission"], "not-requested")
        self.assertEqual(result["packages"]["torch"], "2.17.0.dev20261228+cu135")
        self.assertEqual(result["packages"]["triton-windows"], "3.9.0.post30")
        self.assertEqual(result["packages"]["numpy"], "unverified")
        self.assertIsNone(result["packages"]["unsloth-zoo"])
        self.assertNotIn("private-location", json.dumps(result))
