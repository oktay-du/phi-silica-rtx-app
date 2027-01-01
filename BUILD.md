# Phi Silica RTX 1.2.16 | Windows x64

Private source snapshot. Version source is `desktop_update.py → VERSION`. It must match Version in `scripts/sharedsetup-profile.json`. Desktop entry is `Phi Silica RTX.exe`. The CLI and MCP adapters are included. SharedSetup v3 client changes are integrated into the source. Packaging uses the pinned SharedSetup v2 engine. A v3 registry approval is optional for building.

## Prerequisites

Use Windows x64, CPython 3.14.11 x64 with the GIL as python.exe on PATH, Git for Windows and PowerShell 7 as pwsh. Use a clean source extraction outside the dependency and output directories. No private build dependencies are known. External toolchains and cached binary packages are not shipped. No signing key, user profile, model or account is required for the app folder.

Use PowerShell 7.6 x64 with Microsoft.CodeAnalysis.dll and Microsoft.CodeAnalysis.CSharp.dll under $PSHOME. desktop/Compile.ps1 uses Roslyn with .NET Framework 4.8 reference assemblies. The locked .NET 10 desktop runtime and PowerShell bundle are separate inputs.

Place all files from desktop/dependencies.json below C:\stage\deps using the exact relative keys and SHA-256 values. For a PyPI JSON URL select the matching filename from the urls array. Save the wheel itself. For direct URLs keep the archive unchanged under the key name. Do not unpack these inputs. The desktop builder validates each hash before compilation.

Required paths
- `net.zip`
- `pwsh-lts.nupkg`
- `winruntime.zip`
- `winwindowsdesktop.zip`
- `python.zip`
- `wheels/cffi-2.1.1-cp314-cp314-win_amd64.whl`
- `wheels/cryptography-51.0.1-cp311-abi3-win_amd64.whl`
- `wheels/pycparser-3.12-py3-none-any.whl`

## Build the app folder before creating an installer

Run in PowerShell from the extracted directory containing BUILD.md. Use an existing dependency folder and a new output directory. Git is used for the local file inventory only. Initialize the index once in this clean copy. This creates no commit or remote.

```powershell
$ErrorActionPreference = 'Stop'
git init -q
if ($LASTEXITCODE) { throw 'Git init failed' }
git -c core.autocrlf=false add -f -N -- .
if ($LASTEXITCODE) { throw 'Git inventory failed' }
$env:PYTHONUTF8 = '1'
$env:PYTHON_JIT = '1'
python -B .\scripts\Build-WindowsPackage.py --dependencies C:\stage\deps --output C:\stage\phi-silica-rtx-app-1.2.16 --payload-only
if ($LASTEXITCODE) { throw 'App build failed' }
```

The complete pre-installer directory is `C:\stage\phi-silica-rtx-app-1.2.16\app`. Launch `Phi Silica RTX.exe` inside it. The parent contains profile.json, payload-sha256.json and build.lock.json. Keep the entire app directory together.

## Installer integration

The installer uses the same program for setup and updates. Preserve the profile's Entry, Id, Folder, Preserve and license entries. Keep both scripts/sharedsetup-baseline files. The engine is an external input from https://github.com/oktay-du/SharedSetup/releases/download/v2/SharedSetup-win-x64.zip . Its SHA-256 is `20f0a15ff538a1cf357650c1f1ef338d671fe5a5f34de6fb9a9b8a8bc17f5398`. The builder verifies the ZIP and the engine. A local archive can be supplied with --setup-zip.

This snapshot contains changes after the previous build of the same version. The historical installer lock is in installer-reference/previous-build.lock.json. It is not a lock for this changed payload. Before packaging for distribution increase the app version and matching profile version, refresh generated version metadata and use a new output directory. The following command is for that next version. The guard rejects a changed payload at the previous version.

```powershell
python -B .\scripts\Build-WindowsPackage.py --dependencies C:\stage\deps --output C:\stage\phi-next --setup-zip C:\stage\deps\SharedSetup-win-x64.zip --previous-lock .\installer-reference\previous-build.lock.json
if ($LASTEXITCODE) { throw 'Installer build failed' }
```

Installer name pattern is `phi-silica-rtx-app-<Version>-x64.exe`. No installer is shipped in this source archive.

## Verification

SOURCE-SHA256SUMS covers every other archive member. The fingerprint of the 51 application source files before adding handover documents and any Git-ignored setup inputs is `0056f3c51d9ef1bf54b2765f612a586d89b254d73d9963336113ba85ecc1bc0c`. The build lock generated after extraction also accounts for the indexed handover files.
