# Windows AI setup and repair

Check Windows for missing AI components, restore what is available and test **Phi Silica**, **Phi-3 Mini** and **Aion** independently. Start the guided setup from one PowerShell file. The optional test window lets you check a model without installing a separate chat app.

![Windows AI setup in PowerShell, from detection to the final per-model summary](images/windows-setup.gif)

*Illustrated setup using simulated device states. [View the menu](images/menu.png) · [See the example results](images/result.png)*

## Quick start

### 1. Start directly from a URL

Open PowerShell on Windows x64, paste this line and press **Enter**. It downloads [Start.ps1](Start.ps1) to a temporary file, verifies its SHA-256 hash and launches the menu. Start as a regular user.

```powershell
$app = Join-Path $env:TEMP "$([guid]::NewGuid()).ps1"; iwr -UseBasicParsing 'https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.2.3/Start.ps1' -OutFile $app -ErrorAction Stop; if ((Get-FileHash $app).Hash -eq '4C648EFE46D4518177B853E24989780755FA7BB9986A0A5D44EBF285C90E37BE') { & $app } else { throw 'Download verification failed' }
```

### 2. Download Start.ps1

[**Download Start.ps1**](https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.2.3/Start.ps1) · [Read the script](Start.ps1) · [License](LICENSE)

To keep a local copy, download the file once. Open PowerShell in the download folder and run:

```powershell
.\Start.ps1
```

### First launch

Start as the **Windows user who will use the models**. Press **Enter** for all three models, **1** to inspect Windows first or **3** to choose individual components. PowerShell 7.2+ is used for installation. The starter can offer PowerShell 7 via winget. Package installers may request approval.

**Before confirming setup**, review the [Microsoft Aion preview license](https://github.com/microsoft/Aion-Instruct-Preview-Sample/blob/main/docs/Aion-Instruct-Preview-Pre-Release-EULA.docx). The preview is limited to Windows application development and testing. When Aion is selected, **Enter** or **Y** confirms setup **and accepts the preview terms**. **S** skips the preview and uses the WebGPU alternative. **N** cancels before model installation. With unattended setup, `-Yes` alone skips the preview. Add `-AcceptAionLicense` only after reviewing and accepting the terms.

## What Windows setup checks

**Use your signed-in desktop for package registration.** A remote service session can receive 0x80070005 while initializing Windows package management. Retry from the signed-in desktop. If the Windows API instead returns `CapabilityMissing`, examine the app's registered [systemAIModels capability](https://learn.microsoft.com/en-us/windows/apps/dev-tools/winapp-cli/guides/electron-js-phi-silica) and device eligibility. Setup reports the API state separately from registration.

The [Microsoft Aion preview sample](https://github.com/microsoft/Aion-Instruct-Preview-Sample) lists specific Copilot+ processors for native inference. If the preview returns `EngineErrorEpDeviceUnavailable`, installing the framework alone cannot make it generate. The local WebGPU check is reported separately.

If Windows reports **0x80073CFF**, it refused registration of the native Phi Silica test package. Check [Developer Mode](https://learn.microsoft.com/en-us/windows/apps/get-started/enable-your-device-for-development), follow any restart prompt, and retry Phi Silica. The tool leaves Developer Mode, device discovery and remote debugging under the device owner's control.

For unattended selection in a new PowerShell process use `pwsh -File .\Start.ps1 -Action Setup -Components PhiSilica,Phi3,Aion -Yes`. The preview still requires the separate license switch. In an existing PowerShell window you can use `.\Start.ps1 -Action Setup -Models PhiSilica,Phi3,Aion`.

1. **Detect.** Read the Windows build, graphics drivers, AI component visibility rules, registration for this user, language workload, disabled services, update pauses and restart flags. A package can be present even if an app cannot open a model session. Use **S** to open the corresponding Windows pages and check the UI.
2. **Restore.** After confirmation, setup records a local settings snapshot, attempts to register existing CoreAI files if needed, and checks for applicable Windows AI updates when components appear missing. It offers eligible updates for review. A debloat tool may also have disabled services or hidden the AI settings page.
3. **Verify.** The Windows test requests model preparation if the API reports it is needed, opens a session and checks a short answer. Each selected runtime has its own check. Review the final rows for **YES**, **NO** or **NOT TESTED**, the runtime and a reason. Use **4** to repeat the checks after an update or restart.

**Administrator access.** Start normally. If machine-wide services are disabled or a dedicated AI page filter is in place, the script can offer a separate administrator window. Review the targets and type **REPAIR** to confirm. Windows may show a UAC prompt. Machine repair only handles the listed disabled services and an exact AI-only hide rule. The script skips these changes on devices with management indicators. Service startup changes are recorded locally and are not an automatic system restore point.

## What each result means

| Model | Test | If the check fails |
| --- | --- | --- |
| Phi Silica | Native Windows AI readiness, preparation, session and a verified answer | Check Developer Mode, the graphics driver, Windows AI components and the deployment error. |
| Phi-3 Mini | Microsoft Windows ML with DirectML, then Windows ML on CPU. Ollama is the last fallback. | Check the .NET SDK, download integrity and GPU driver. |
| Aion | The Microsoft preview framework runs first when licensed. ONNX WebGPU is used if it fails or is skipped. | Read the preview error and check the WebGPU adapter. |

**Three separate Microsoft paths.** Phi Silica uses the built-in Windows AI language model. Aion uses Microsoft's separately registered preview framework on compatible devices. Phi-3 Mini runs as an app-managed model through [Windows ML and ONNX Runtime GenAI](https://learn.microsoft.com/en-us/windows/ai/models/get-started-models-genai). A Windows ML deployment does not register Phi-3 as a replacement for Phi Silica in Windows Settings.

The first Phi-3 setup downloads about 2.14 GB of [Microsoft Phi-3 Mini 4K ONNX weights](https://huggingface.co/microsoft/Phi-3-mini-4k-instruct-onnx) at a pinned revision and verifies every file. The script builds a local x64 test executable for Microsoft.ML.OnnxRuntimeGenAI.WinML 0.20.0. It tries DirectML, then CPU, and installs Ollama only if both fail. Run **4** to verify without new downloads. The Phi-3 result separates successful generation from the answer check. A wrong answer stays visible and does not trigger a new runtime download. The runtime column identifies the working path. Failed attempts stay visible even when another route succeeds.

## Windows Update and hardware

Start with stable Windows Update, reboot when prompted and retry setup. If servicing files were removed, use **Settings > System > Recovery > Fix problems using Windows Update** when available. Hardware, OS rollout, SDK, registration and driver compatibility affect Windows AI availability.

For GPU-based Phi Silica, check [Microsoft's current requirements](https://learn.microsoft.com/en-us/windows/ai/apis/phi-silica) before changing channels. Microsoft lists Developer Mode, a supported vendor driver and a compatible Experimental build for the preview. **7** opens upgrade guidance. **8** offers Insider settings and a link to review an optional third-party channel tool. Enrollment is a separate choice. No device ID or signed model catalog is changed.

## Test individual models

Choose **4** to repeat the checks. Phi-3 tries Windows ML before any fallback. Aion tests the registered preview before trying the browser runtime. When Phi Silica fails, the report leaves its native status visible and points to any other working model for local text. A different model cannot unlock the built-in Windows API.

![Switch between Phi Silica, Phi-3 Mini and Aion in the test window](images/model-test.gif)

*Real window rendered with simulated replies. [View the test window](images/test-window.png)*

Choose **5** and select a runtime. Enter a short prompt and click **Run test**. Each selection uses that backend only. Use **4** for a fresh report on all three. The test window uses already installed runtimes.

## Installation details

- Windows x64, Windows 11 build 26100 or newer for the native probe. Setup may install the .NET 10 SDK and build and register a per-user Windows AI test package. The package is a diagnostic bridge. Registration can require Developer Mode.
- Setup can install dependencies with winget, NuGet and PyPI, start Ollama on localhost and download multiple GB per model. The first run requires internet. Optional media tools include speech, image processing and OCR.
- The [Aion preview](https://github.com/microsoft/Aion-Instruct-Preview-Sample/releases/tag/v1.1.0.2) and [WebGPU variant](https://huggingface.co/microsoft/Aion-1.0-Instruct-2.3B-ONNX-WebGPU) have independent dependencies. Setup continues with the remaining selections after a component failure.
- Keep local diagnostics private. Remove a runtime or model through its own package manager. Changes to Windows services and installed packages can persist after the script exits.

## PowerShell examples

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

