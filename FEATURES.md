# PHI 1.2.16 · Feature inventory

Generated from source declarations. Availability, permissions and hardware are checked at runtime.
Native dialogs are curated where listed. Options and aliases can refer to the same feature.

Run from the repository root. Use the JSON export for input schemas, annotations and optional MCP namespaces.

```text
python scripts/Build-FeatureInventory.py --json
python scripts/Build-FeatureInventory.py --search ui-back
python agent.py schema ui-back
```

## Commands

Append the CLI column to `python agent.py`. Check the schema before supplying arguments.

| CLI | MCP | Read-only hint | Description |
| --- | --- | --- | --- |
| `call app.update.check` | `phi_app__update__check` | True | Check GitHub Releases online for a stable Windows x64 update. |
| `call app.update.install` | `phi_app__update__install` | False | Recheck, download, verify and open interactive Windows setup. User approval required. |
| `call app.update.status` | `phi_app__update__status` | True | Read the app version and stable GitHub release source. |
| `call appearance.accessibility` | `phi_appearance__accessibility` | True | Read text size, contrast and motion preferences. |
| `call appearance.accessibility-set` | `phi_appearance__accessibility_set` | False | Save display preferences for the next desktop session. |
| `call appearance.language` | `phi_appearance__language` | True | Read the saved interface language and supported codes. |
| `call appearance.language-set` | `phi_appearance__language_set` | False | Save the interface language for the next desktop session. |
| `call appearance.matrix` | `phi_appearance__matrix` | True | Read the saved Matrix background setting. |
| `call appearance.matrix-set` | `phi_appearance__matrix_set` | False | Save the Matrix background preference for the next desktop session. |
| `capabilities` | `capabilities` | True | Describe this app and available control actions without starting services. |
| `call media.batch` | `phi_media__batch` | False | Process a JSON list of file and output pairs inside PHI_MEDIA_HOME. |
| `call media.ocr` | `phi_media__ocr` | False | Recognize an image within PHI_MEDIA_HOME. |
| `call media.run` | `phi_media__run` | False | Process local media without replacing an existing output. |
| `model-answer` | `model_answer` | True | Answer an explicit text prompt on the configured local model. |
| `model-list` | `model_list` | True | List models advertised by the configured local inference server. |
| `model-summary` | `model_summary` | True | Summarize explicit text on the configured local model. |
| `call models.ask` | `phi_models__ask` | False | Query an installed backend. |
| `call models.chat` | `phi_models__chat` | False | Send one message to a trusted local llama.cpp, PhiBridge or compatible server. |
| `call models.compare` | `phi_models__compare` | False | Run the same prompt on Phi-3 and Phi-4 in sequence. |
| `call models.open` | `phi_models__open` | False | Open the selected installed model. |
| `call models.verify` | `phi_models__verify` | False | Test installed models. |
| `call models.window` | `phi_models__window` | False | Open the Windows test window. |
| `call providers.status` | `phi_providers__status` | True | Separate Windows AI, providers and optional SDK detection. No inference. |
| `call system.apps` | `phi_system__apps` | False | Open Windows installed apps. |
| `call system.check` | `phi_system__check` | True | Read component status. |
| `call system.plan` | `phi_system__plan` | True | Inspect installation plan without installing. |
| `call system.restore` | `phi_system__restore` | False | Restore a Windows AI snapshot group with explicit approval. |
| `call system.restore-preview` | `phi_system__restore_preview` | True | Inspect a snapshot group without applying it. |
| `call system.setup` | `phi_system__setup` | False | Install selected comma-separated components. Aion preview license is not accepted. |
| `call text.run` | `phi_text__run` | False | Run a native Windows AI text operation. |
| `ui-back` | `ui_back` | False | Go back one level in the advertised navigation scope. |
| `ui-current` | `ui_current` | True | Read the current route in the advertised navigation scope. |
| `ui-navigate` | `ui_navigate` | False | Select a route without starting a workflow. |
| `ui-routes` | `ui_routes` | True | List valid navigation targets without opening a window. |
| `call ui.back` | `phi_ui__back` | False | Return one level within the control session. |
| `call ui.navigate` | `phi_ui__navigate` | False | Select a control page without executing a task. |
| `call ui.state` | `phi_ui__state` | True | Read this control session's route and available destinations. |

## Powershell Options

- `-Action Apps`
- `-Action Ask`
- `-Action Channels`
- `-Action Check`
- `-Action Full`
- `-Action MachineRepair`
- `-Action Media`
- `-Action Menu`
- `-Action OCR`
- `-Action Open`
- `-Action Plan`
- `-Action Prereqs`
- `-Action RestoreApps`
- `-Action RestoreSnapshot`
- `-Action Settings`
- `-Action Setup`
- `-Action Test`
- `-Action Text`
- `-Action Upgrade`
- `-Action Verify`
- `-Backend Aion`
- `-Backend Auto`
- `-Backend NeuralSplice`
- `-Backend Phi3`
- `-Backend Phi4`
- `-Backend Windows`
- `-ComputeBackend Auto`
- `-ComputeBackend cpu`
- `-ComputeBackend dml`
- `-Language de`
- `-Language en`
- `-Language es`
- `-Language fr`
- `-Language it`
- `-Language tr`
- `-Models AIDevGallery`
- `-Models Aion`
- `-Models Copilot`
- `-Models FoundryJS`
- `-Models FoundryLocal`
- `-Models Media`
- `-Models Phi3`
- `-Models Phi4`
- `-Models PhiSilica`
- `-Models PowerToys`
- `-Operation context`
- `-Operation embed`
- `-Operation generate`
- `-Operation prompt-length`
- `-Operation rewrite`
- `-Operation stream`
- `-Operation structured`
- `-Operation summarize`
- `-Operation table`
- `-RestoreGroup All`
- `-RestoreGroup Filters`
- `-RestoreGroup Privacy`
- `-RestoreGroup Services`
- `-Tool cutout`
- `-Tool erase`
- `-Tool scale`
- `-Tool speech`

## Desktop Pages

- `Chat`
- `Diagnostics`
- `Media`
- `Models & apps`
- `Overview`
- `Settings`
- `Text recognition`
- `Text tools`
- `Windows`

## Ui Routes

- `chat`
- `diagnostics`
- `home`
- `media`
- `models`
- `ocr`
- `settings`
- `settings.update`
- `text`
- `windows`

<!-- features-sha256 1bfae7dc6f4de46fecb42160b45170388cb1bcabf9df1681affc25edabc43c23 -->
