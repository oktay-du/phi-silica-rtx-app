"""Typed local Phi commands. Requests use stdin, never interpolated command text."""

import json
import os
import subprocess
import sys
import time
from pathlib import Path

from bridge import Bridge, schema

HERE = Path(__file__).resolve().parent
BACKENDS = ["Auto", "Windows", "Phi3", "Phi4", "NeuralSplice", "Aion"]
TEXT = [
    "generate",
    "summarize",
    "rewrite",
    "structured",
    "table",
    "embed",
    "context",
    "prompt-length",
    "stream",
]
SCRIPT = """
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
[Console]::InputEncoding=[Text.UTF8Encoding]::new($false)
$p = [Console]::In.ReadToEnd() | ConvertFrom-Json -AsHashtable
& ./Start.ps1 @p
"""


def provider_evidence():
    """Report SDK discovery separately from a CLI or a verified generation."""
    from importlib.util import find_spec

    try:
        sdk = find_spec("foundry_local_sdk") is not None
    except (ImportError, ValueError, OSError):
        sdk = False
    return {
        "native": ["Windows"],
        "providers": [name for name in BACKENDS if name not in ("Auto", "Windows")],
        "optional": {"foundry_local_sdk": sdk, "foundryCLI": "not tested"},
        "generation": "not tested",
    }


def invoke(action, **params):
    if action not in (
        "Plan",
        "Check",
        "Text",
        "Ask",
        "OCR",
        "Media",
        "Verify",
        "Test",
        "Open",
        "Apps",
        "Setup",
        "RestoreSnapshot",
    ):
        raise ValueError("Unsupported action")
    if action not in ("Plan", "Check") and os.name != "nt":
        raise RuntimeError("Requires Windows")
    data = json.dumps(dict(Action=action, **params))
    bundled = HERE / "dotnet" / "dotnet.exe"
    if os.getenv("APP_CONTROL_DESKTOP_EXE") and bundled.is_file():
        cmd = [
            str(bundled),
            "exec",
            "--runtimeconfig",
            "host.runtimeconfig.json",
            "pwsh/pwsh.dll",
            "-NoProfile",
            "-NoLogo",
            "-NonInteractive",
            "-STA",
            "-File",
            "Host.ps1",
        ]
    else:
        cmd = ["pwsh", "-NoLogo", "-NoProfile", "-NonInteractive", "-Command", SCRIPT]
    result = subprocess.run(
        cmd,
        check=False,
        input=data,
        encoding="utf8",
        capture_output=True,
        timeout=7200 if action == "Setup" else 900,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        cwd=HERE,
    )
    if result.returncode:
        raise RuntimeError(
            result.stderr.strip() or f"PowerShell returned {result.returncode}"
        )
    if action in ("Ask", "Text") and not result.stdout.strip():
        raise RuntimeError("No generation response returned by the provider")
    if action in ("Plan", "Check") and not result.stdout.strip():
        raise RuntimeError("No diagnostic output returned by the Windows runtime")
    return {"action": action, "output": result.stdout.strip()}


def local_chat(prompt, model="autotune", port=8080):
    if not 1024 <= port <= 65535:
        raise ValueError("Invalid port")
    import http.client

    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=180)
    try:
        body = {
            "model": model,
            "messages": [{"role": "user", "content": prompt}],
            "stream": False,
            "max_tokens": 512,
        }
        conn.request(
            "POST",
            "/v1/chat/completions",
            json.dumps(body),
            {"Content-Type": "application/json"},
        )
        response = conn.getresponse()
        if response.status != 200:
            raise ValueError(f"Local server HTTP {response.status}")
        reply = json.loads(response.read(2_000_000))
        return {
            "model": reply.get("model"),
            "answer": reply["choices"][0]["message"]["content"],
        }
    finally:
        conn.close()


def media_path(name, output=False):
    folder = Path(os.environ["PHI_MEDIA_HOME"]).resolve(strict=True)
    path = (folder / name).resolve()
    if (
        not path.is_relative_to(folder)
        or (output and path.exists())
        or (not output and not path.is_file())
    ):
        raise ValueError("Expected a safe local media path")
    return str(path)


def media(tool, file, output, language="en", mask=None):
    params = {
        "Tool": tool,
        "InputFile": media_path(file),
        "OutputFile": media_path(output, True),
        "Language": language,
    }
    if tool == "erase":
        if not mask:
            raise ValueError("Mask required")
        params["Mask"] = media_path(mask)
    return invoke("Media", **params)


def setup_selected(components):
    allowed = {
        "PhiSilica",
        "Phi3",
        "Phi4",
        "Aion",
        "Media",
        "PowerToys",
        "AIDevGallery",
        "FoundryLocal",
        "Copilot",
        "FoundryJS",
    }
    names = [n.strip() for n in components.split(",")]
    if not names or not set(names) <= allowed:
        raise ValueError("Unknown setup component")
    return invoke("Setup", Components=",".join(names), Yes=True)


def matrix_setting(enabled=None):
    path = (
        Path(os.environ.get("LOCALAPPDATA", Path.home()))
        / "App-Verbund"
        / "Phi"
        / "matrix.json"
    )
    if enabled is not None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(enabled), encoding="utf8")
    try:
        return {"enabled": path.read_text("utf8").strip() != "false"}
    except FileNotFoundError:
        return {"enabled": True}


def access(zoom=None, contrast=None, reduce=None):
    path = (
        Path(os.environ.get("LOCALAPPDATA", Path.home()))
        / "App-Verbund"
        / "Phi"
        / "accessibility.json"
    )
    if zoom is None:
        try:
            return json.loads(path.read_text("utf8"))
        except (ValueError, OSError):
            return {"zoom": 100, "contrast": False, "reduce": False}
    if zoom not in (100, 125, 150, 175, 200):
        raise ValueError("Unsupported text size")
    path.parent.mkdir(parents=True, exist_ok=True)
    value = {"zoom": zoom, "contrast": contrast, "reduce": reduce}
    path.write_text(json.dumps(value), encoding="utf8")
    return value


def compare(prompt, device="Auto"):
    rows = []
    for backend in ["Phi3", "Phi4"]:
        start = time.monotonic()
        try:
            result = invoke(
                "Ask", Prompt=prompt, Backend=backend, ComputeBackend=device
            )
        except RuntimeError as exc:
            result = {"error": str(exc)}
        rows.append(dict(backend=backend, elapsed_s=time.monotonic() - start, **result))
    return rows


def batch(tool, items, language="en"):
    rows = json.loads(items)
    if not isinstance(rows, list) or not 1 <= len(rows) <= 100:
        raise ValueError("Select 1–100 files")
    seen = set()
    for row in rows:
        if (
            not isinstance(row, dict)
            or set(row) != {"file", "output"}
            or not all(isinstance(v, str) and v for v in row.values())
        ):
            raise ValueError("Each item requires file and output")
        media_path(row["file"])
        dest = str(media_path(row["output"], True)).casefold()
        if dest in seen:
            raise ValueError("Duplicate output")
        seen.add(dest)
    return [media(tool, **row, language=language) for row in rows]


def _update(*args, **kwargs):
    import desktop_update

    return desktop_update.update(*args, **kwargs)


def build():
    import ui_language

    app = Bridge(
        "phi",
        [
            "home",
            "diagnostics",
            "models",
            "text",
            "media",
            "chat",
            "ocr",
            "windows",
            "settings",
            "settings.update",
        ],
    )
    app.add(
        "appearance.language",
        "Read the saved interface language and supported codes.",
        schema(),
        lambda: {
            "language": ui_language.language(),
            "supported": list(ui_language.LANGUAGES),
        },
    )
    app.add(
        "appearance.language-set",
        "Save the interface language for the next desktop session.",
        schema(language=list(ui_language.LANGUAGES), confirm="boolean"),
        ui_language.select,
        "write",
    )
    app.add(
        "app.update.status",
        "Read the app version and stable GitHub release source.",
        schema(),
        lambda: _update("status"),
    )
    app.add(
        "app.update.check",
        "Check GitHub Releases online for a stable Windows x64 update.",
        schema(include_preview_="boolean"),
        lambda **kw: _update("check", **kw),
        "online",
    )
    app.add(
        "app.update.install",
        "Recheck, download, verify and open interactive Windows setup. User approval required.",
        schema(
            target="string",
            review_id="string",
            confirmed="boolean",
            include_preview_="boolean",
        ),
        lambda **kw: _update("install", **kw),
        "download",
    )
    app.add(
        "appearance.accessibility",
        "Read text size, contrast and motion preferences.",
        schema(),
        access,
    )
    app.add(
        "appearance.accessibility-set",
        "Save display preferences for the next desktop session.",
        schema(zoom="integer", contrast="boolean", reduce="boolean", confirm="boolean"),
        access,
        "write",
    )
    app.add(
        "appearance.matrix",
        "Read the saved Matrix background setting.",
        schema(),
        matrix_setting,
    )
    app.add(
        "appearance.matrix-set",
        "Save the Matrix background preference for the next desktop session.",
        schema(enabled="boolean", confirm="boolean"),
        matrix_setting,
        "write",
    )
    app.add(
        "system.plan",
        "Inspect installation plan without installing.",
        schema(components_="string"),
        lambda components=None: invoke(
            "Plan", **({"Components": components} if components else {})
        ),
    )
    app.add(
        "providers.status",
        "Separate Windows AI, providers and optional SDK detection. No inference.",
        schema(),
        provider_evidence,
    )
    app.add("system.check", "Read component status.", schema(), lambda: invoke("Check"))
    app.add(
        "models.verify",
        "Test installed models.",
        schema(confirm="boolean"),
        lambda: invoke("Verify"),
        "inference",
    )
    app.add(
        "models.window",
        "Open the Windows test window.",
        schema(backend=BACKENDS, confirm="boolean"),
        lambda backend: invoke("Test", Backend=backend),
        "open",
    )
    app.add(
        "models.ask",
        "Query an installed backend.",
        schema(
            prompt="string",
            backend=BACKENDS,
            device_=["Auto", "dml", "cpu"],
            confirm="boolean",
        ),
        lambda prompt, backend, device="Auto": invoke(
            "Ask", Prompt=prompt, Backend=backend, ComputeBackend=device
        ),
        "inference",
    )
    app.add(
        "models.chat",
        "Send one message to a trusted local llama.cpp, PhiBridge or compatible server.",
        schema(prompt="string", model_="string", port_="integer", confirm="boolean"),
        local_chat,
        "inference",
    )
    app.add(
        "text.run",
        "Run a native Windows AI text operation.",
        schema(
            operation=TEXT,
            prompt="string",
            schema_="string",
            followup_="string",
            confirm="boolean",
        ),
        lambda operation, prompt, schema=None, followup=None: invoke(
            "Text", Operation=operation, Prompt=prompt, Schema=schema, FollowUp=followup
        ),
        "inference",
    )
    app.add(
        "media.ocr",
        "Recognize an image within PHI_MEDIA_HOME.",
        schema(file="string", confirm="boolean"),
        lambda file: invoke("OCR", InputFile=media_path(file)),
        "inference",
    )
    app.add(
        "media.run",
        "Process local media without replacing an existing output.",
        schema(
            tool=["speech", "cutout", "scale", "erase"],
            file="string",
            output="string",
            language_=["en", "de", "fr", "it", "tr", "es"],
            mask_="string",
            confirm="boolean",
        ),
        media,
        "write",
    )
    app.add(
        "models.open",
        "Open the selected installed model.",
        schema(backend=BACKENDS, confirm="boolean"),
        lambda backend: invoke("Open", Backend=backend),
        "open",
    )
    app.add(
        "system.apps",
        "Open Windows installed apps.",
        schema(confirm="boolean"),
        lambda: invoke("Apps"),
        "open",
    )
    app.add(
        "system.setup",
        "Install selected comma-separated components. Aion preview license is not accepted.",
        schema(components="string", confirm="boolean"),
        setup_selected,
        "install",
    )
    app.add(
        "models.compare",
        "Run the same prompt on Phi-3 and Phi-4 in sequence.",
        schema(prompt="string", device_=["Auto", "dml", "cpu"], confirm="boolean"),
        compare,
        "inference",
    )
    app.add(
        "media.batch",
        "Process a JSON list of file and output pairs inside PHI_MEDIA_HOME.",
        schema(
            tool=["speech", "cutout", "scale"],
            items="string",
            language_=["en", "de", "fr", "it", "tr", "es"],
            confirm="boolean",
        ),
        batch,
        "write",
    )
    groups = ["All", "Services", "Filters", "Privacy"]
    app.add(
        "system.restore-preview",
        "Inspect a snapshot group without applying it.",
        schema(snapshot_="string", group_=groups),
        lambda snapshot="", group="All": invoke(
            "RestoreSnapshot",
            SnapshotName=snapshot,
            RestoreGroup=group,
            PreviewOnly=True,
        ),
    )
    app.add(
        "system.restore",
        "Restore a Windows AI snapshot group with explicit approval.",
        schema(snapshot_="string", group_=groups, confirm="boolean"),
        lambda snapshot="", group="All": invoke(
            "RestoreSnapshot", SnapshotName=snapshot, RestoreGroup=group, Yes=True
        ),
        "restore",
    )
    return app


if __name__ == "__main__":
    from app_control_v1 import prefer_registered_python

    prefer_registered_python("agent", HERE)
    try:
        args = sys.argv[1:]
        if not args and os.getenv("APP_CONTROL_DESKTOP_EXE"):
            args = json.loads(os.environ.pop("APP_CONTROL_PHI_ARGS", "[]"))
        if args == ["--runtime-local"]:
            from app_control_v1 import local_instance

            print(json.dumps(local_instance()))
            sys.exit(0)
        sys.exit(build().cli(args, [str(HERE / "agent.py")]))
    except Exception as error:  # noqa: BLE001 - isolate command and transport failures
        print(str(error), file=sys.stderr)
        sys.exit(1)
