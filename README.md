# Phi Silica RTX

[![Latest release](https://img.shields.io/github/v/release/oktay-du/phi-silica-rtx-app)](https://github.com/oktay-du/phi-silica-rtx-app/releases/latest) [![Downloads](https://img.shields.io/github/downloads/oktay-du/phi-silica-rtx-app/total)](https://github.com/oktay-du/phi-silica-rtx-app/releases) [![Quality](https://github.com/oktay-du/phi-silica-rtx-app/actions/workflows/quality.yml/badge.svg?branch=main)](https://github.com/oktay-du/phi-silica-rtx-app/actions/workflows/quality.yml) [![Security](https://github.com/oktay-du/phi-silica-rtx-app/actions/workflows/security.yml/badge.svg?branch=main)](https://github.com/oktay-du/phi-silica-rtx-app/actions/workflows/security.yml)

**Check Windows AI and test local models**

Find missing Windows AI components, check whether Phi Silica is available and test alternative local models individually.

[Windows x64 · EXE](https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.2.16-build.3/phi-silica-rtx-app-1.2.16-x64.exe) · [Debian · DEB](https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.2.16-build.3/phi-silica-rtx_1.2.16-3_all.deb)

[Website](https://oktay-du.github.io/phi-silica-rtx-app/) · [Release v1.2.16-build.3](https://github.com/oktay-du/phi-silica-rtx-app/releases/tag/v1.2.16-build.3) · [SHA-256](https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.2.16-build.3/SHA256SUMS.txt) · [Deutsch](https://oktay-du.github.io/phi-silica-rtx-app/)

[![Phi Silica RTX · Windows](docs/images/phi-view-1.png)](https://oktay-du.github.io/phi-silica-rtx-app/#tour)

## Features · Windows AI, local models and media tools

<details>
<summary>Find out what Windows AI can run</summary>

Check the Windows services, installed apps and model readiness after a cleanup. Review the repair plan before restoring selected components. Some steps need administrator approval. Installation and a successful model test are separate checks.

</details>

<details>
<summary>Compare Phi Silica with local alternatives</summary>

Send the same question to the Windows backend and to an installed Phi-3 or Phi-4 model. Test CPU or DirectML where supported. Check which provider answered, especially when automatic selection is enabled.

</details>

<details>
<summary>Turn notes into a summary or a table</summary>

With a compatible Windows language model, shorten a long note, rewrite a paragraph or extract a table. Test structured JSON output and streaming separately to see what your Windows build supports.

</details>

<details>
<summary>Read a screenshot or transcribe a video</summary>

Use text recognition to copy words from an image. With the speech model and FFmpeg installed, choose the spoken language and save the transcript of an audio or video file as a new text file.

</details>

<details>
<summary>Edit images and process a batch</summary>

Use the optional media models to remove a background, double the image dimensions or erase an object with a mask. Save each result as a new PNG. For batches, the CLI and MCP accept pairs of input and output files inside the configured media folder.

</details>

<details>
<summary>Use the command line, connect an AI assistant or manage a second PC</summary>

Run the first line in PowerShell from the Windows installation folder to list commands. The second line starts the local MCP server. In your AI client, enter the full executable path as the command and supply each argument separately.

```powershell
& ".\Phi Silica RTX.exe" --cli commands
& ".\Phi Silica RTX.exe" --cli mcp
```

Ask your assistant to inspect the available actions with `capabilities`. The assistant uses the app’s local permissions.

The suite aims to let one AI assistant manage several apps across your home network. With [SharedSetup](https://github.com/oktay-du/SharedSetup) Network enabled and the Windows PCs paired, use SharedApps to select the target PC explicitly and request a startup check for `phi`. Only supported management actions work remotely. App-specific MCP tools run locally and required approvals still apply.

</details>

## Windows

Run the EXE and review the destination and licenses in SharedSetup. The installer includes the desktop, CLI and MCP server. To update, back up your settings, close the app and run the new EXE. Clear **SharedSetup Network** if you do not want its optional per-user startup component.

Check availability before adding packages. An RTX GPU alone does not establish Phi Silica support. An answer from a local model tests only that provider.

Run these separately in PowerShell from the installation folder. The second command starts the app’s stdio MCP server.

```powershell
& ".\Phi Silica RTX.exe" --cli commands
& ".\Phi Silica RTX.exe" --cli mcp
```

## Debian

Connect to a local model server. Microsoft Phi Silica, Windows diagnostics and repair require Windows.

```sh
sudo apt install ./phi-silica-rtx_1.2.16-3_all.deb
phi-silica-rtx commands
phi-silica-rtx mcp
```

[Debian · CLI & MCP](packaging-deb/HOWTO.md)

<details>
<summary>Install or update from the CLI or an MCP client</summary>

From the download folder, review the plan for an empty destination.

```powershell
$setup = ".\phi-silica-rtx-app-1.2.16-x64.exe"
$ziel = "$env:LOCALAPPDATA\Programs\phi-silica-rtx-app"
$env:SHAREDSETUP_REPORT = "$env:TEMP\phi-plan.txt"
Start-Process $setup -Wait -ArgumentList "--plan install `"$ziel`" --no-network"
Get-Content $env:SHAREDSETUP_REPORT
```

Run the next command only after reviewing the plan and accepting the licenses shown in the wizard.

```powershell
Start-Process $setup -Wait -PassThru -ArgumentList "--apply install `"$ziel`" --confirm --accept --no-network"
```

To update, use the registered directory and replace `install` with `update` in both commands. For MCP, launch the downloaded installer with `--setup-mcp`. `setup_plan` identifies the operation. `setup_install` / `setup_update` apply it after local review and confirmation.

</details>

<details>
<summary>Source and packaging</summary>

Every Windows release must be an installable SharedSetup EXE. Validate the desktop, CLI, MCP and runtime files against the pinned [SharedSetup catalog](https://github.com/oktay-du/SharedSetup/tree/fa5fb37b516e22ccc8295265cbfc7be0e0c46109/catalog). The Debian builder reads the same repository using `SHAREDSETUP_COMMIT=fa5fb37b516e22ccc8295265cbfc7be0e0c46109`.

[Download Start.ps1 · 1.2.16](Start.ps1) · Source checkout only

SHA-256 `F2E4C37A10C5CCA084C466F1E79C925A5F8BE1FC58924FA61AB0F224EB1A5ADD`

[Feature list](docs/reference/FEATURES.md)

</details>

[License](LICENSE) · [Issues](https://github.com/oktay-du/phi-silica-rtx-app/issues) · [Security](https://github.com/oktay-du/phi-silica-rtx-app/security/policy)
