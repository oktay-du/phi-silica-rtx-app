#!/usr/bin/python3 -I
"""Use the installed payload. No elevated setup or system service at first launch."""

import os
import sys
from pathlib import Path

sys.dont_write_bytecode = True
os.umask(0o077)
args = sys.argv[1:] or ["commands"]
data = Path(__file__).resolve().parents[1] / "lib" / "phi-silica-rtx"

# Only expose operations that work without the Windows PowerShell runtime.
sys.path.insert(0, str(data))
import agent
from bridge import Bridge, schema

os.environ.pop("APP_CONTROL_DESKTOP_EXE", None)
os.environ.pop("APP_CONTROL_NAVIGATION", None)
app = Bridge("phi", ["home", "models", "chat"])
app.add(
    "models.chat",
    "Send a prompt to a local Chat Completions server.",
    schema(prompt="string", model_="string", port_="integer", confirm="boolean"),
    agent.local_chat,
    "inference",
)
try:
    raise SystemExit(app.cli(args, ["-I", str(Path(__file__).resolve())]))
except (ValueError, RuntimeError, KeyError, OSError) as error:
    print(str(error), file=sys.stderr)
    raise SystemExit(1)
