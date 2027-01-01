"""Build x64 application from locally staged dependencies. See dependencies.json."""

import hashlib
import json
import runpy
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

here = Path(__file__).resolve().parent
repo = here.parent
deps, output = (Path(s).resolve() for s in sys.argv[1:])
output.mkdir(exist_ok=True, parents=True)
pins = json.loads((here / "dependencies.json").read_text())
for name, info in pins.items():
    if hashlib.sha256((deps / name).read_bytes()).hexdigest() != info["sha256"]:
        raise ValueError(name)


def contents(name, prefix="", dest=""):
    with zipfile.ZipFile(deps / name) as z:
        return {
            dest + k[len(prefix) :]: z.read(k)
            for k in z.namelist()
            if k.startswith(prefix) and not k.endswith("/")
        }


def pack(files):
    path = output / "bundle.zip"
    with zipfile.ZipFile(path, "w") as z:
        for key, value in sorted(files.items()):
            if key.startswith("/") or ".." in Path(key).parts:
                raise ValueError(key)
            z.writestr(
                zipfile.ZipInfo(key, (2026, 1, 1, 0, 0, 0)),
                value,
                compress_type=zipfile.ZIP_DEFLATED,
            )
    return hashlib.sha256(path.read_bytes()).hexdigest()


for name, raw in contents("net.zip", "build/.NETFramework/v4.8/").items():
    if name.endswith(".dll") and "/" not in name:
        (output / name).write_bytes(raw)
files = contents("winruntime.zip", dest="dotnet/")
files.update(contents("winwindowsdesktop.zip", dest="dotnet/"))
files.update(contents("pwsh-lts.nupkg", "tools/net10.0/any/win/", "pwsh/"))
files["Start.ps1"] = (repo / "Start.ps1").read_bytes()
files["Host.ps1"] = (here / "Host.ps1").read_bytes()
files["LICENSE"] = (repo / "LICENSE").read_bytes()
files["host.runtimeconfig.json"] = json.dumps(
    {
        "runtimeOptions": {
            "tfm": "net10.0",
            "configProperties": {
                "System.Runtime.TieredCompilation": True,
                "System.Runtime.TieredPGO": True,
            },
            "framework": {"name": "Microsoft.WindowsDesktop.App", "version": "10.0.16"},
        }
    }
).encode()
files.update(contents("python.zip", dest="python/"))
for name in pins:
    if name.endswith(".whl"):
        files.update(contents(name, dest="python/"))
files["python/python314._pth"] = b"python314.zip\n.\n..\n"
for name in (
    "desktop_update.py",
    "desktop_session.py",
    "ui_language.py",
    "agent.py",
    "bridge.py",
    "app_control_v1.py",
):
    files[name] = (repo / name).read_bytes()
digest = pack(files)
# Compile the same offline translations used by the Python adapter into WinForms.
locale = runpy.run_path(str(repo / "ui_language.py"))
messages = json.dumps(locale["MESSAGES"], ensure_ascii=False)
zip_path = output / "bundle.zip"
(output / "Payload.cs").write_text(
    "static class Payload {public const int Length="
    + str(zip_path.stat().st_size)
    + ";public const string Messages="
    + json.dumps(messages, ensure_ascii=False)
    + ';public const string Hash="'
    + digest.upper()
    + '";}'
)
subprocess.run(
    ["pwsh", "-NoProfile", "-File", str(here / "Compile.ps1"), str(output)], check=True
)
with (output / "Phi Silica RTX.exe").open("ab") as out, zip_path.open("rb") as source:
    shutil.copyfileobj(source, out)
