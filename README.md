# Phi Silica RTX

[![Latest release](https://img.shields.io/github/v/release/oktay-du/phi-silica-rtx-app)](https://github.com/oktay-du/phi-silica-rtx-app/releases/latest) [![Downloads](https://img.shields.io/github/downloads/oktay-du/phi-silica-rtx-app/total)](https://github.com/oktay-du/phi-silica-rtx-app/releases) [![Quality](https://github.com/oktay-du/phi-silica-rtx-app/actions/workflows/quality.yml/badge.svg?branch=main)](https://github.com/oktay-du/phi-silica-rtx-app/actions/workflows/quality.yml) [![Security](https://github.com/oktay-du/phi-silica-rtx-app/actions/workflows/security.yml/badge.svg?branch=main)](https://github.com/oktay-du/phi-silica-rtx-app/actions/workflows/security.yml)

[![Phi Silica RTX · Repair Windows AI. Test Phi Silica](docs/images/phi-cover.png)](https://oktay-du.github.io/phi-silica-rtx-app/)

**Repair Windows AI. Test Phi Silica.** Restore supported Windows AI services and missing packages after a cleanup. Test Phi Silica on this PC and check which other local models run.

[Download for Windows x64 · v1.2.16](https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.2.16/phi-silica-rtx-app-1.2.16-x64.exe) · [Project website](https://oktay-du.github.io/phi-silica-rtx-app/) · [Suite directory](https://oktay-du.github.io/DNA-Workbench-Suite/phi-silica-rtx-app/) · [Release notes](https://github.com/oktay-du/phi-silica-rtx-app/releases/tag/v1.2.16) · [SHA-256](https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.2.16/SHA256SUMS.txt)

**Windows 1.2.16.** Check Windows AI readiness and run local model diagnostics. Model access depends on your Windows version, hardware, policies and selected runtime. A successful installation does not establish model availability. The installer is unsigned. Verify its SHA-256 before running it. The public source snapshot and the packaged Windows build are versioned separately.

![Phi Silica RTX desktop tour showing windows ai overview, text tools, media tools, settings](docs/images/phi-tour.gif)

[Get started](#get-started) · [Desktop gallery](#desktop-gallery) · [Feature inventory](docs/reference/FEATURES.md) · [CLI and MCP](docs/reference/APP_CONTROL.md) · [License](LICENSE)

## Check availability

Inspect Windows AI components, review available setup actions and test a local model before using it in an app.

The screenshots preview version 1.2.13. The Windows download is the published version shown on the button. A local fallback can answer even when the native Windows API is unavailable.

![Phi Silica RTX · windows ai overview, models and apps, text tools](docs/images/phi-walkthrough.gif)

[Windows AI overview](docs/images/phi-view-1.png) · [Models and apps](docs/images/phi-view-2.png) · [Text tools](docs/images/phi-view-3.png)

## Get started

1. Download the **Windows x64 updater** above. It supports a new installation and an update. Python is included for setup.
2. Close the running app, review the destination and choose whether to create desktop and Start menu shortcuts. The standalone installer uses German prompts.
3. Open **Phi Silica RTX.exe**. Under **Settings → General → Language**, choose English, Deutsch, Türkçe or العربية. Arabic uses a right-to-left layout. The language is saved locally.

Use **Settings → Update** to check for a newer release online. The Matrix effect, reduced motion, contrast and text size are configurable. Technical logs and system dialogs can use their original language.

Use Windows 11 x64. The app bundles its automation runtime. Optional model downloads, Microsoft services, media components and package management can require internet access.

## Desktop gallery

Windows AI overview | Text tools
--- | ---
[![Windows AI overview](docs/images/phi-overview.png)](docs/images/phi-overview.png) | [![Text tools](docs/images/phi-text.png)](docs/images/phi-text.png)

Media tools | Settings
--- | ---
[![Media tools](docs/images/phi-media.png)](docs/images/phi-media.png) | [![Settings](docs/images/phi-settings.png)](docs/images/phi-settings.png)

<details>
<summary><strong>What's new in 1.2.12</strong></summary>

- **Restore removed Windows AI components.** Review missing packages and disabled services, then confirm the repair. Setup saves a settings snapshot before machine changes. Windows controls which packages are available for your build, hardware and region.
- **Verify each model.** Test Phi Silica through the Windows API, Phi-3 Mini and Phi-4 Mini through Windows ML, and Aion through its preview runtime. Availability varies by hardware and Windows build.
- **Work with text.** Use chat, summaries, rewrites, structured output and embeddings when supported. A successful generation test is distinct from a package being installed.
- **Read and edit media.** Recognize text, transcribe audio, remove backgrounds, enlarge images or erase a masked area. Choose the tool, review input and output paths and install optional dependencies as needed.
- **Diagnose a failure.** Check the affected backend and review its output before a repair. A failed download alone does not establish hardware incompatibility.
- **Control optional features.** Choose the models and apps to install. Preview licenses, downloads and elevated actions require review. The interface language is independent of the transcription language.

</details>

## Automation

```powershell
& ".\Phi Silica RTX.exe" --cli commands
& ".\Phi Silica RTX.exe" --cli schema text.run
& ".\Phi Silica RTX.exe" --cli mcp
```

Start MCP from a client that supports stdio. Review each schema and required permissions before executing a tool.

## PowerShell quick start

Earlier standalone version · [Download Start.ps1 · 1.2.12](https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.2.12/Start.ps1) for the script entry point. Check the digest before launching. The desktop installer above is the simplest way to get the complete app.

For builds from this checkout, the SHA-256 of [Start.ps1](Start.ps1) is `9709D752B89A5EE1C244E943C634E0303553D0A92B3D0A462B89765CADA93926`.

```powershell
Get-FileHash .\Start.ps1 -Algorithm SHA256
.\Start.ps1
```

## Why this tool

Windows AI availability is hard to read from Settings alone: a package can be installed while no model session opens, a fallback can answer while the native API stays unavailable, and removal tools can leave services and registrations behind. This tool separates those states instead of blending them into one green checkmark.

| | |
| --- | --- |
| **Honest per-model results** | Phi Silica, Phi-3 Mini, Phi-4 Mini and Aion are tested independently with a real generation probe. The final summary shows **YES**, **NO** or **NOT TESTED**, the runtime that answered and the reason. A DirectML, CPU, Ollama or WebGPU fallback is labelled as a fallback and never reported as native Phi Silica or as unlocking a Windows feature. |
| **Consent before installation** | Nothing is installed before you choose components and confirm. Only the requirements of your selection are checked and installed. Confirmation prompts default to **No**. |
| **Pinned, verified downloads** | Model weights are revision-pinned and hash-verified file by file. Winget installs try a pinned version first, Python packages install with `--require-hashes`, NuGet restores run in locked mode, and the release asset itself is hash-pinned in this README and attested by CI. |
| **Repair with a way back** | Before machine repair, the affected service, page-filter and privacy values are saved to a local snapshot. `-Action RestoreSnapshot` restores them. Recall settings are never changed. |
| **One file, no chat app needed** | The guided setup, diagnostics, model tests and the optional test window all start from the single `Start.ps1`. Foundry Local CLI and the Foundry JS SDK stay independently optional. |

### First launch

Start as the **Windows user who will use the models**. Nothing is installed before you choose components and confirm setup. Review any missing packages for your selection before installation. Enter opens the selection. Press Enter again to keep the defaults or enter **only** the numbers you want. Type **B** to return. Use **1** in the main menu for diagnostics.

| Default selection | Optional models and apps |
| --- | --- |
| 1. Phi Silica (Windows API) | 4. Phi-4 Mini Instruct (Windows ML) |
| 2. Phi-3 Mini (Windows ML) | 5. PowerToys · 6. AI Dev Gallery |
| 3. Aion (preview or WebGPU) | 7. Foundry Local CLI · 8. Ollama · 9. Media · 10. Microsoft Copilot · 11. Foundry JS SDK |

For example, **2,4,5,6** installs the two Mini clients, PowerToys and AI Dev Gallery. This choice skips the Windows repair phase and the Aion preview. Dedicated model runtimes may need additional SDK packages on first use. After selection and confirmation, the script checks only the requirements your selection needs, drawn from WinGet, Node.js LTS with npm (22.19+), .NET 10 SDK, Python 3.11, Edge WebView2, Visual C++ x64, Windows App Runtime and Desktop VCLibs. The small VCLibs package is also a prerequisite for Foundry Local. App-specific frameworks are resolved by the official installer. A missing Store or deployment service is reported separately. The prerequisites alone do not install the optional apps or weights. Use `-Action Check` to inspect the PC without setup. Winget installs try a pinned version first and fall back to the current version with a warning, Python packages install with pinned hashes, and `-Action RestoreSnapshot` restores service start types, the AI settings page filter and consent values from the newest snapshot written before repair. Setup, Verify and Prereqs exit non-zero when a selected component fails or a requirement stays missing, so unattended runs can rely on the exit code.

[PowerToys Advanced Paste](https://learn.microsoft.com/windows/powertoys/advanced-paste) can use Phi Silica on compatible Windows systems. You can also select Foundry Local or Ollama as a provider in PowerToys. [Foundry Local](https://learn.microsoft.com/windows/ai/foundry-local/get-started) uses its own catalog and model cache. Choose a supported variant there, restart PowerToys and refresh the model list. [AI Dev Gallery](https://github.com/microsoft/ai-dev-gallery) lets you select supported models per sample. An account and Visual Studio are optional for trying the gallery. Additional downloads or developer tools can be necessary to run or export a sample. Neither app turns a local model into a system language model.

### Local model choices

[Phi-4 Mini Instruct](https://huggingface.co/microsoft/Phi-4-mini-instruct-onnx) is an optional 3.44 GB INT4 text model. Its revision and file hashes are pinned. Choose 4 for DirectML with a CPU fallback. The larger Phi-4 Multimodal model needs its own media-aware client. It is not included. Small models can repeat words or give incorrect answers. The smoke test only checks one reference question.

The [Microsoft Aion Hugging Face model](https://huggingface.co/microsoft/Aion-1.0-Instruct-2.3B-ONNX-WebGPU) runs through WebGPU when setup skips the preview or the preview cannot answer. It runs in the test client. Windows selects the system language model independently. [Phi Cookbook](https://github.com/microsoft/PhiCookBook) provides implementation examples.



**Before confirming setup**, review the [Microsoft Aion preview license](https://github.com/microsoft/Aion-Instruct-Preview-Sample/blob/main/docs/Aion-Instruct-Preview-Pre-Release-EULA.docx). The preview is limited to Windows application development and testing. When Aion is selected, **Y** confirms setup **and accepts the preview terms**. **S** skips the preview and uses the WebGPU alternative. **N** or **Enter** cancels before model installation. With unattended setup, `-Yes` alone skips the preview. Add `-AcceptAionLicense` only after reviewing and accepting the terms.

### Shared Windows ML providers

Run `.\Start.ps1 -Action Prereqs` to prepare all shared tools without selecting apps. Normal setup prepares only the tools your selected components need, after you confirm. On Windows 11 build 26100+ the script builds a small .NET helper using Microsoft.Windows.AI.MachineLearning 2.1.1. [Windows ML](https://learn.microsoft.com/windows/ai/new-windows-ml/initialize-execution-providers) checks the device and prepares NVIDIA TensorRT-RTX, Intel OpenVINO and ONNX WebGPU when offered. This may download packages. Certified variants have priority. The Windows catalog can offer WebGPU as uncertified. Unavailable providers are reported separately. Check only lists installed packages. Provider readiness applies to the helper process. Model clients still select their own execution providers. This step does not activate Phi Silica or install the Foundry Local CLI.

### Optional Node.js project (11)

Choose **11** or `.\Start.ps1 -Action Setup -Components FoundryJS`. This creates an isolated local project in `%LOCALAPPDATA%\PhiSilicaRTXApp\foundry-js\2.5.0-7.82.1` with pinned versions of [foundry-local-sdk](https://learn.microsoft.com/azure/foundry-local/reference/reference-sdk-current) and [openai](https://github.com/openai/openai-node). The installer uses npm ci with an embedded lockfile and runs the SDK native installer separately. The health test loads both libraries without an API key, model download or cloud inference. Direct the OpenAI client to a local endpoint before sending content. Option 7 installs the independent Foundry Local CLI. The SDK can run without it.

## What Windows setup checks

**Use your signed-in desktop for package registration.** A remote service session can receive 0x80070005 while initializing Windows package management. Retry from the signed-in desktop. If the Windows API instead returns `CapabilityMissing`, examine the app's registered [systemAIModels capability](https://learn.microsoft.com/en-us/windows/apps/dev-tools/winapp-cli/guides/electron-js-phi-silica) and device eligibility. Setup reports the API state separately from registration.

The [Microsoft Aion preview sample](https://github.com/microsoft/Aion-Instruct-Preview-Sample) lists specific Copilot+ processors for native inference. If the preview returns `EngineErrorEpDeviceUnavailable`, installing the framework alone cannot make it generate. The local WebGPU check is reported separately.

If Windows reports **0x80073CFF**, it refused registration of the native Phi Silica test package. Check [Developer Mode](https://learn.microsoft.com/en-us/windows/apps/get-started/enable-your-device-for-development), follow any restart prompt, and retry Phi Silica. The tool leaves Developer Mode, device discovery and remote debugging under the device owner's control.

For unattended selection in a new PowerShell process use `pwsh -File .\Start.ps1 -Action Setup -Components PhiSilica,Phi3,Aion -Yes`. The preview still requires the separate license switch. In an existing PowerShell window you can use `.\Start.ps1 -Action Setup -Models PhiSilica,Phi3,Aion`.

1. **Detect.** Read the Windows build, graphics drivers, AI component visibility rules, registration for this user, language workload, disabled services, update pauses and restart flags. A package can be present even if an app cannot open a model session. Use **S** to open the corresponding Windows pages and check the UI.
2. **Restore.** After confirmation, setup records a settings snapshot, checks local text and image generation blocks and tries to register missing system packages for the current user. Windows Update can supply eligible components. Windows AI requests the language model on demand.
3. **Verify.** The Windows test requests model preparation if the API reports it is needed, opens a session and checks a short answer. Each selected runtime has its own check. Review the final rows for **YES**, **NO** or **NOT TESTED**, the runtime and a reason. Use **4** to repeat the checks after an update or restart.

**Administrator access.** Start normally. Review the list before typing **REPAIR**. Machine repairs can require UAC. On a personal PC, repair can restore disabled delivery services, an AI-only page filter and text and image generation access. This can let apps request model access. It saves the affected privacy values in a local JSON backup before changing them. Per-app denials and Recall settings are preserved. If management or policy checks fail, consult the administrator.

### Restore packages after an AI removal tool

[WinUtil](https://winutil.christitus.com/code-reference/tweaks/z--advanced-tweaks---caution/windowsai/) removes apps as well as disabling services. [RemoveWindowsAI](https://github.com/zoicware/RemoveWindowsAI) can also remove model components. Press **1** to inspect this user, then **Enter** for setup or **3** and **1** for Phi Silica alone.

- **Windows packages.** Setup checks CoreAI and WindowsWorkload.CBS, local Client.AIX and AI Fabric manifests, and, when elevated, staged system or Store packages for selected text and image workloads. It verifies registration after each attempt. If payloads were removed, Windows Update can offer matching software packages. Missing system files may require a repair through Settings > System > Recovery. Setup does not enable Recall, force an unsupported device or copy model files from other PCs.
- **Optional Store apps.** Use menu R to review missing [Microsoft Copilot](https://apps.microsoft.com/detail/9NHT9RB2F4HD) and [Microsoft 365 Copilot](https://apps.microsoft.com/detail/9WZDNCRD29V9) individually. Press **R** or run `.\Start.ps1 -Action RestoreApps` to retry only those apps. WinGet installs the exact Store product and the script verifies its registration. These apps may use cloud services. Neither is required for local model tests.
- **Automation.** The default unattended setup skips optional Store apps. Include them explicitly to request installation. `-Action RestoreApps -Yes` requests both missing Store apps and accepts the Store source terms. Review package terms separately. `-RepairDisabled` authorizes the listed local service, page and privacy repairs in the current scope. Local snapshots stay on your device.

## What each result means

| Model | Test | If the check fails |
| --- | --- | --- |
| Phi Silica | Native Windows AI readiness, preparation, session and a verified answer | Check Developer Mode, the graphics driver, Windows AI components and the deployment error. |
| Phi-4 Mini | Optional Windows ML generation, DirectML then CPU | Check free space, validated weights and drivers. |
| Phi-3 Mini | Microsoft Windows ML with DirectML, then Windows ML on CPU. Ollama is the last fallback. | Check the .NET SDK, download integrity and GPU driver. |
| Aion | The Microsoft preview framework runs first when licensed. ONNX WebGPU is used if it fails or is skipped. | Read the preview error and check the WebGPU adapter. |

**Separate Microsoft runtimes.** Phi Silica uses the built-in Windows AI language model. Aion uses Microsoft's separately registered preview framework on compatible devices. Phi-3 Mini runs as an app-managed model through [Windows ML and ONNX Runtime GenAI](https://learn.microsoft.com/en-us/windows/ai/models/get-started-models-genai). A Windows ML deployment does not register Phi-3 as a replacement for Phi Silica in Windows Settings.

The first Phi-3 setup downloads about 2.14 GB of [Microsoft Phi-3 Mini 4K ONNX weights](https://huggingface.co/microsoft/Phi-3-mini-4k-instruct-onnx) at a pinned revision and verifies every file. The script builds a local x64 test executable for Microsoft.ML.OnnxRuntimeGenAI.WinML 0.20.0. It tries DirectML, then CPU, and installs Ollama only if both fail. Run **4** to verify without new downloads. The Phi-3 result separates successful generation from the answer check. A wrong answer stays visible and does not trigger a new runtime download. The runtime column identifies the working path. Failed attempts stay visible even when another route succeeds.

## Windows Update and hardware

Start with stable Windows Update, reboot when prompted and retry setup. If servicing files were removed, use **Settings > System > Recovery > Fix problems using Windows Update** when available. Hardware, OS rollout, SDK, registration and driver compatibility affect Windows AI availability.

For GPU-based Phi Silica, check [Microsoft's current requirements](https://learn.microsoft.com/en-us/windows/ai/apis/phi-silica) before changing channels. Microsoft lists Developer Mode, a supported vendor driver and a compatible Experimental build for the preview. **7** opens upgrade guidance. **8** offers Insider settings and a link to review an optional third-party channel tool. Enrollment is a separate choice. No device ID or signed model catalog is changed.

## Test individual models with the script

Choose **4** to repeat the checks. Phi-3 tries Windows ML before any fallback. Aion tests the registered preview before trying the browser runtime. When Phi Silica fails, the report leaves its native status visible and points to any other working model for local text. A different model cannot unlock the built-in Windows API.

## Installation details

- Windows x64, Windows 11 build 26100 or newer for the native probe. Setup may install the .NET 10 SDK and build and register a per-user Windows AI test package. The package is a diagnostic bridge. Registration can require Developer Mode.
- Setup can install dependencies with winget, NuGet and PyPI, start Ollama on localhost and download multiple GB per model. The first run requires internet. Optional media tools include speech, image processing and OCR.
- The [Aion preview](https://github.com/microsoft/Aion-Instruct-Preview-Sample/releases/tag/v1.1.0.2) and [WebGPU variant](https://huggingface.co/microsoft/Aion-1.0-Instruct-2.3B-ONNX-WebGPU) have independent dependencies. Setup continues with the remaining selections after a component failure.
- Keep local diagnostics private. Remove a runtime or model through its own package manager. Changes to Windows services and installed packages can persist after the script exits.

## Store troubleshooting

When WinGet reports **0x8A15005E**, its Store certificate check failed. Review the system clock and App Installer version. In a desktop terminal, setup opens the exact product in Microsoft Store. Confirm Install if prompted. The script checks package registration and leaves certificate verification enabled. Redirected sessions print the Store link. If registration is missing after the timeout, run Check after the Store finishes.

## PowerShell examples

```powershell
.\Start.ps1 -Action Setup -Components Phi4,PowerToys,AIDevGallery
.\Start.ps1 -Action Ask -Backend Phi4 -Prompt "Explain why leaves change color."
.\Start.ps1 -Action Setup -Components FoundryLocal
```

```powershell
# Display the setup plan without downloading models
.\Start.ps1 -Action Plan

# Inspect the machine with PowerShell 7
.\Start.ps1 -Action Check

# Try all three text families (the default selection)
.\Start.ps1 -Action Setup -Models PhiSilica,Phi3,Aion

# Install and test Aion only
.\Start.ps1 -Action Setup -Models Aion

# Test all three families and install speech and image tools
.\Start.ps1 -Action Full

# Observe a real generation check or open the optional three-model test window
.\Start.ps1 -Action Verify
.\Start.ps1 -Action Test
.\Start.ps1 -Action Ask -Backend Phi3 -Prompt "Explain how a heat pump works."
.\Start.ps1 -Action Ask -Backend Aion -Prompt "Summarize how a rainbow forms."

# Create a new output file. Existing results are protected.
.\Start.ps1 -Action Media -Tool scale -InputFile ./sample.png -OutputFile ./sample-2x.png
.\Start.ps1 -Action Media -Tool speech -Language en -InputFile ./sample.wav -OutputFile ./sample.txt
```

Use **Setup** again to retry an individual component. Check the first failure in its row. Downloads, administrative policy, SDK versions, package registration and GPU support can fail independently. Opening the desktop client or checking package presence does not establish that the model generated a response.

## License

[PolyForm Noncommercial 1.0.0](LICENSE) applies to the project's original code. Review the terms for commercial use. Windows, models, packages and external tools are distributed by their respective providers under separate terms. The download includes application source and verification metadata. No Windows binaries or model weights are included.


## Native text and automation (source checkout)

The updated menu offers **T** for native text tools. Use `-Action Text -Operation summarize -Prompt "Synthetic example"` with the installed Windows bridge. Other operations are generate, rewrite, structured (requires -Schema), table, embed, context (requires -FollowUp), prompt-length and stream. The stream operation returns the completed text, without intermediate terminal events. Ask will not install an absent Aion WebGPU backend.

The optional Python 3.10+ adapter in this repository uses PowerShell 7. Run `python agent.py commands`, `python agent.py schema text.run`, `python agent.py mcp-config`, `python agent.py json` or `python agent.py mcp`. MCP uses newline-delimited stdio and the methods initialize, tools/list and tools/call. For JSON-RPC use commands.list, commands.schema and command.execute. The control-session navigation stack is independent of native Windows dialogs.

```json
{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"phi_system__plan","arguments":{}}}
{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"phi_text__run","arguments":{"operation":"table","prompt":"A 1, B 2","confirm":true}}}
{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"phi_models__chat","arguments":{"port":8080,"model":"autotune","prompt":"Test","confirm":true}}}
```

Enable specific actions for JSON-RPC and MCP using the comma-separated host variable PHI_ALLOW, for example `text.run,models.chat`. They also require confirm=true. Set PHI_MEDIA_HOME for local OCR and media operations. File requests must remain under that directory. The local chat adapter uses /v1/chat/completions on literal loopback without redirects. Choose only trusted local services. A local gateway can itself forward requests. No setup or repair commands are exposed to MCP.

## Common app control v1

Use `capabilities` to discover portable commands and `schema` for their arguments.
Use `mcp-config --namespaced` when combining several servers in one client.
[CLI and MCP reference, local model configuration and error codes](docs/reference/APP_CONTROL.md).
