# Windows AI setup and repair

Check Windows for missing AI components, restore what is available and test **Phi Silica**, **Phi-3 Mini** and **Aion** independently. Start the guided setup from one PowerShell file. The optional test window lets you check a model without installing a separate chat app.

![Windows AI setup in PowerShell, from detection to the final per-model summary](images/windows-setup.gif)

*Illustrated setup using simulated device states. [View the menu](images/menu.png) · [See the example results](images/result.png)*

## Quick start

### 1. Start directly from a URL

Open PowerShell on Windows x64, paste this line and press **Enter**. It downloads [Start.ps1](Start.ps1) to a temporary file, verifies its SHA-256 hash and launches the menu. Start as a regular user.

```powershell
$app = Join-Path $env:TEMP "$([guid]::NewGuid()).ps1"; iwr -UseBasicParsing 'https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.1.0/Start.ps1' -OutFile $app -ErrorAction Stop; if ((Get-FileHash $app).Hash -eq 'C33D2B1EEA2ED23B87B7600D88FE0E1E245FCE9341F715783158F35B3A46CF42') { & $app } else { throw 'Download verification failed' }
```

### 2. Download Start.ps1

[**Download Start.ps1**](https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.1.0/Start.ps1) · [Read the script](Start.ps1) · [License](LICENSE)

To keep a local copy, download the file once. Open PowerShell in the download folder and run:

```powershell
.\Start.ps1
```

### First launch

Start as the **Windows user who will use the models**. Press **Enter** for all three models, **1** to inspect Windows first or **3** to choose individual components. PowerShell 7.2+ is used for installation. The starter can offer PowerShell 7 via winget. Package installers may request approval.

**Before confirming setup**, review the [Microsoft Aion preview license](https://github.com/microsoft/Aion-Instruct-Preview-Sample/blob/main/docs/Aion-Instruct-Preview-Pre-Release-EULA.docx). The preview is limited to Windows application development and testing. When Aion is selected, **Enter** or **Y** confirms setup **and accepts the preview terms**. **S** skips the preview and uses the WebGPU alternative. **N** cancels before model installation. With unattended setup, `-Yes` alone skips the preview. Add `-AcceptAionLicense` only after reviewing and accepting the terms.

## What Windows setup checks

1. **Detect.** Read the Windows build, graphics drivers, AI component visibility rules, registration for this user, language workload, disabled services, update pauses and restart flags. A package can be present even if an app cannot open a model session. Use **S** to open the corresponding Windows pages and check the UI.
2. **Restore.** After confirmation, setup records a local settings snapshot, attempts to register existing CoreAI files if needed, and checks for applicable Windows AI updates when components appear missing. It offers eligible updates for review. A debloat tool may also have disabled services or hidden the AI settings page.
3. **Verify.** The Windows test requests model preparation if the API reports it is needed, opens a session and checks a short answer. Each selected runtime has its own check. Review the final rows for **YES**, **NO** or **NOT TESTED**, the runtime and a reason. Use **4** to repeat the checks after an update or restart.

**Administrator access.** Start normally. If machine-wide services are disabled or a dedicated AI page filter is in place, the script can offer a separate administrator window. Review the targets and type **REPAIR** to confirm. Windows may show a UAC prompt. Machine repair only handles the listed disabled services and an exact AI-only hide rule. The script skips these changes on devices with management indicators. Service startup changes are recorded locally and are not an automatic system restore point.

## What each result means

| Model | Test | If the check fails |
| --- | --- | --- |
| Phi Silica | Native Windows AI readiness, preparation, session and a verified answer | Check Developer Mode, the graphics driver, Windows AI components and the deployment error. |
| Phi-3 Mini | Local Ollama, model download if needed and a completed response | Check available RAM, local storage and the Ollama service. CPU inference is possible. |
| Aion | Microsoft preview check, then ONNX WebGPU if skipped or unsuccessful | Review the runtime shown in the result. Full setup tries both paths. |

Only the Phi Silica row indicates native Windows language model generation. Phi-3 and Aion run separately. A failed runtime or a missing component can be repaired even when a previous test failed. A local fallback does not enable features inside other Windows apps.

## Windows Update and hardware

Start with stable Windows Update, reboot when prompted and retry setup. If servicing files were removed, use **Settings > System > Recovery > Fix problems using Windows Update** when available. Hardware, OS rollout, SDK, registration and driver compatibility affect Windows AI availability.

For GPU-based Phi Silica, check [Microsoft's current requirements](https://learn.microsoft.com/en-us/windows/ai/apis/phi-silica) before changing channels. Microsoft lists Developer Mode, a supported vendor driver and a compatible Experimental build for the preview. **7** opens upgrade guidance. **8** offers Insider settings and a link to review an optional third-party channel tool. Enrollment is a separate choice. No device ID or signed model catalog is changed.

## Test individual models

![Switch between Phi Silica, Phi-3 Mini and Aion in the test window](images/model-test.gif)

*Real window rendered with simulated replies. [View the test window](images/test-window.png)*

Choose **5** and select a runtime. Enter a short prompt and click **Run test**. Each selection uses that backend only. Use **4** for a fresh report on all three. No model is downloaded by the test window.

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
.\Start.ps1 -Action Ask -Backend Ollama -Prompt "Explain how a heat pump works."
.\Start.ps1 -Action Ask -Backend Aion -Prompt "Summarize how a rainbow forms."

# Create a new output file. Existing results are protected.
.\Start.ps1 -Action Media -Tool scale -InputFile ./sample.png -OutputFile ./sample-2x.png
.\Start.ps1 -Action Media -Tool speech -Language en -InputFile ./sample.wav -OutputFile ./sample.txt
```

Use **Setup** again to retry an individual component. Check the first failure in its row. Downloads, administrative policy, SDK versions, package registration and GPU support can fail independently. Opening the desktop client or checking package presence does not establish that the model generated a response.

## License

[PolyForm Noncommercial 1.0.0](LICENSE) applies to the project's original code. Review the terms for commercial use. Windows, models, packages and external tools are distributed by their respective providers under separate terms. The download includes application source and verification metadata. No Windows binaries or model weights are included.

