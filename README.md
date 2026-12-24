# Phi Silica RTX App

**Set up local AI on Windows and check which models actually answer.** One PowerShell file includes the menu, a Windows desktop client and optional speech and image tools. A missing NPU or a failed model does not stop the rest of the selected setup.

## Quick start

### 1. Start directly from a URL

Open PowerShell on Windows x64, paste this line and press **Enter**. It downloads [Start.ps1](Start.ps1) to a temporary file, verifies its SHA-256 hash and launches the menu. Start as a regular user.

```powershell
$app = Join-Path $env:TEMP "$([guid]::NewGuid()).ps1"; iwr -UseBasicParsing 'https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.0.0/Start.ps1' -OutFile $app -ErrorAction Stop; if ((Get-FileHash $app).Hash -eq 'D79E074B1AAC35AD733548E22520DB53971CF275A29CFD9737ADDC49C5653741') { & $app } else { throw 'Download verification failed' }
```

### 2. Download Start.ps1

[**Download Start.ps1**](https://github.com/oktay-du/phi-silica-rtx-app/releases/download/v1.0.0/Start.ps1) · [Read the script](Start.ps1) · [License](LICENSE)

To keep a local copy, download the file once. Open PowerShell in the download folder and run:

```powershell
.\Start.ps1
```

### First launch

Both options open the same menu. Press **Enter** for setup, **2** for the full setup or **3** to select individual features. Review the selection and confirm the downloads. The app can offer to install PowerShell 7 via winget if needed. Windows may request approval for individual packages.

| Feature | What gets tested | When it cannot run |
| --- | --- | --- |
| Windows Phi Silica | Windows AI readiness, model preparation and a short generation check | See the deployment error and try Phi-3 or Aion. |
| Phi-3 Mini | Ollama on localhost, model discovery, download if missing, then a completed answer | Check local memory, disk space and the Ollama service. Ollama can use the CPU. |
| Aion | With separate consent, the Microsoft preview framework and a generation check | The WebGPU version has its own files and generation test. Full setup tries both. |
| Local media | Whisper, an image cutout model, 2× scaling and masked erasing | Setup verifies model files and runtime availability. Test each operation with your files. |
| Windows OCR | Text extraction from a local image using an installed recognition language | A native client and a matching Windows language are required. |

**Aion is included in the default setup.** Press **Enter** at the main menu to try Phi Silica, Phi‑3 and Aion independently. To select Aion alone, choose **3** in the main menu, then **3** in the component list.

At the Aion prompt, review the [Microsoft preview terms](https://github.com/microsoft/Aion-Instruct-Preview-Sample/releases/tag/v1.1.0.2). Type **`ACCEPT`** in uppercase to try the preview, or press **Enter** to skip it. If the preview is skipped or fails, setup tries the [WebGPU variant](https://huggingface.co/microsoft/Aion-1.0-Instruct-2.3B-ONNX-WebGPU). Full setup also tests WebGPU after a successful preview.

For unattended setup, `-Yes` alone skips the preview. Only supply `-AcceptAionLicense` if you have read and accepted the preview terms. The setup summary reports each component separately.

## What setup changes

- **Windows:** On Windows 11 build 26100 or newer the app can install the .NET 10 SDK, build an x64 Windows AI client with NuGet, then request per-user package registration. Registration depends on Windows policy and may require Developer Mode. Windows decides whether its AI component is available. If Windows offers model preparation, the client requests it. No hardware ID or system model catalog is edited.
- **Other engines:** Setup can install dependencies with Windows Package Manager, start the local Ollama service and download Phi-3 Mini. Depending on your selection, it can install Microsoft runtime packages, Python 3.11 environments, FFmpeg and model files from upstream providers. Allow several GB of free storage per model. The first setup needs internet access and may take a while.
- **Hardware:** Windows AI support varies by API, Windows build, drivers and rollout. A compatible GPU can support native text on some PCs without an NPU. An RTX label alone cannot guarantee native Phi Silica. The local alternatives run inside this application. See [Microsoft's Windows AI requirements](https://learn.microsoft.com/en-us/windows/ai/apis/troubleshooting).
- **Updates:** Use stable Windows Update first. The Upgrade menu explains the recommendation and can open Windows Update. For a documented preview-only feature, check Release Preview first. Use Beta only if the feature is announced for that channel. The optional Channels menu opens Windows settings or the third-party OfflineInsiderEnroll project for review. It does not enroll the PC or run a channel changer. A preview is a separate system decision.
- **Privacy:** Local prompts and media are passed to the selected local runtime. Setup contacts package registries and model providers. Temporary request files are removed on normal exit. Generated files, model downloads, installed programs and runtime caches remain on the device. Do not post unredacted logs or personal files in public issues.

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

# Open the Windows client or ask a local model directly
.\Start.ps1 -Action Open
.\Start.ps1 -Action Ask -Backend Ollama -Prompt "Explain how a heat pump works."
.\Start.ps1 -Action Ask -Backend Aion -Prompt "Summarize how a rainbow forms."

# Create a new output file. Existing results are protected.
.\Start.ps1 -Action Media -Tool scale -InputFile ./sample.png -OutputFile ./sample-2x.png
.\Start.ps1 -Action Media -Tool speech -Language en -InputFile ./sample.wav -OutputFile ./sample.txt
```

Use **Setup** again to retry an individual component. Check the first failure in its row. Downloads, administrative policy, SDK versions, package registration and GPU support can fail independently. Opening the desktop client or checking package presence does not establish that the model generated a response.

## License

[PolyForm Noncommercial 1.0.0](LICENSE) applies to the project's original code. Review the terms for commercial use. Windows, models, packages and external tools are distributed by their respective providers under separate terms. The download includes application source and verification metadata. No Windows binaries or model weights are included.

