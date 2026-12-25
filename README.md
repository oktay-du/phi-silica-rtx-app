<div align="center">

# Windows AI setup and repair

**Check Windows for missing AI components, restore what is available, and test Phi Silica, Phi-3 Mini, Phi-4 Mini and Aion independently — from one PowerShell file.**

[![Latest release](https://img.shields.io/github/v/release/oktay-du/phi-silica-rtx-app)](https://github.com/oktay-du/phi-silica-rtx-app/releases)
[![Security and release checks](https://github.com/oktay-du/phi-silica-rtx-app/actions/workflows/security.yml/badge.svg)](https://github.com/oktay-du/phi-silica-rtx-app/actions/workflows/security.yml)
[![Platform: Windows 11 x64](https://img.shields.io/badge/platform-Windows%2011%20x64-blue)](#installation-details)
[![License: PolyForm Noncommercial 1.0.0](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-lightgrey)](LICENSE)

[**Download Start.ps1**](https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.2.6/Start.ps1) · [Quick start](#quick-start) · [What each result means](#what-each-result-means) · [PowerShell examples](#powershell-examples) · [Security](SECURITY.md)

</div>

![Windows AI setup in PowerShell, from detection to the final per-model summary](images/windows-setup.gif)

*Illustrated setup using simulated device states. [View the menu](images/menu.png) · [See the example results](images/result.png)*

## Why this tool

Windows AI availability is hard to read from Settings alone: a package can be installed while no model session opens, a fallback can answer while the native API stays unavailable, and removal tools can leave services and registrations behind. This tool separates those states instead of blending them into one green checkmark.

| | |
| --- | --- |
| **Honest per-model results** | Phi Silica, Phi-3 Mini, Phi-4 Mini and Aion are tested independently with a real generation probe. The final summary shows **YES**, **NO** or **NOT TESTED**, the runtime that answered and the reason. A DirectML, CPU, Ollama or WebGPU fallback is labelled as a fallback and never reported as native Phi Silica or as unlocking a Windows feature. |
| **Consent before installation** | Nothing is installed before you choose components and confirm. Only the requirements of your selection are checked and installed. Confirmation prompts default to **No**. |
| **Pinned, verified downloads** | Model weights are revision-pinned and hash-verified file by file. Winget installs try a pinned version first, Python packages install with `--require-hashes`, NuGet restores run in locked mode, and the release asset itself is hash-pinned in this README and attested by CI. |
| **Repair with a way back** | Before machine repair, the affected service, page-filter and privacy values are saved to a local snapshot. `-Action RestoreSnapshot` restores them. Recall settings are never changed. |
| **One file, no chat app needed** | The guided setup, diagnostics, model tests and the optional test window all start from the single `Start.ps1`. Foundry Local CLI and the Foundry JS SDK stay independently optional. |

## What's new in 1.2.6

- Component selection and consent now happen before any prerequisite is installed, and confirmation prompts default to No.
- Failed `Setup`, `Verify` and `Prereqs` runs exit non-zero, so unattended runs can rely on the exit code.
- Dependencies are pinned end to end: winget versions with an explicit fallback warning, pip `--require-hashes`, NuGet lock files with locked restore, and the Foundry native installer restricted to nuget.org with Microsoft signature checks.
- The Ollama `phi3:mini` digest is verified after pull; a mismatch is not used.
- New `-Action RestoreSnapshot` restores service start types, the AI settings page filter and consent values from the newest repair snapshot, without touching Recall.
- Read-only `Check` no longer takes the workspace lock, `Plan` and `Check` report honestly off Windows, and PhiMini answers are cut at hallucinated follow-up turns.
- The current `Microsoft.WindowsAppRuntime.2` winget ID replaces the deprecated `.2.0` package.

Full notes: [release v1.2.6](https://github.com/oktay-du/phi-silica-rtx-app/releases/tag/v1.2.6).

## Contents

- [Quick start](#quick-start)
- [What Windows setup checks](#what-windows-setup-checks)
- [What each result means](#what-each-result-means)
- [Windows Update and hardware](#windows-update-and-hardware)
- [Test individual models](#test-individual-models)
- [Installation details](#installation-details)
- [Store troubleshooting](#store-troubleshooting)
- [PowerShell examples](#powershell-examples)
- [License](#license)

## Quick start

### 1. Download Start.ps1

[**Download Start.ps1**](https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.2.6/Start.ps1) · [Read the script](Start.ps1) · [License](LICENSE)

To keep a local copy, download the file once. Open PowerShell in the download folder and run:

```powershell
.\Start.ps1
```

### 2. Verify and start the pinned release

Open PowerShell on Windows x64, paste this line and press **Enter**. It downloads [Start.ps1](Start.ps1) to a temporary file, verifies its SHA-256 hash and launches the menu. Start as a regular user.

```powershell
$app = Join-Path $env:TEMP "$([guid]::NewGuid()).ps1"; iwr -UseBasicParsing 'https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.2.6/Start.ps1' -OutFile $app -ErrorAction Stop; if ((Get-FileHash $app).Hash -eq '221243B70E5740961A7FCA76422B168C1668482F19082D6EC8E105DA4BFD6537') { & $app } else { throw 'Download verification failed' }
```

### Verify the download yourself

The pinned release is `v1.2.6`. Its `Start.ps1` SHA-256 is:

```text
221243B70E5740961A7FCA76422B168C1668482F19082D6EC8E105DA4BFD6537
```

With the [GitHub CLI](https://cli.github.com/) you can also verify the build attestation that CI created for the tagged release:

```powershell
gh attestation verify .\Start.ps1 -R oktay-du/phi-silica-rtx-app
```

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



**Before confirming setup**, review the [Microsoft Aion preview license](https://github.com/microsoft/Aion-Instruct-Preview-Sample/blob/main/docs/Aion-Instruct-Preview-Pre-Release-EULA.docx). The preview is limited to Windows application development and testing. When Aion is selected, **Enter** or **Y** confirms setup **and accepts the preview terms**. **S** skips the preview and uses the WebGPU alternative. **N** cancels before model installation. With unattended setup, `-Yes` alone skips the preview. Add `-AcceptAionLicense` only after reviewing and accepting the terms.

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

## Test individual models

Choose **4** to repeat the checks. Phi-3 tries Windows ML before any fallback. Aion tests the registered preview before trying the browser runtime. When Phi Silica fails, the report leaves its native status visible and points to any other working model for local text. A different model cannot unlock the built-in Windows API.

![Switch between Phi Silica, Phi-3 Mini and Aion in the test window](images/model-test.gif)

*Real window rendered with simulated replies. [View the test window](images/test-window.png)*

Choose **5** and select a runtime. Enter a short prompt and click **Run test**. Each selection starts with that backend; Phi-3 can fall back to Ollama and Aion to WebGPU, and the answering engine is shown with the result. Use **4** for a fresh report on all three. The test window uses already installed runtimes.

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

