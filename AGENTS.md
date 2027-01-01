# Windows AI command adapters

Use the existing Start.ps1 action dispatch for installed Windows components. Python 3.10+ is optional for the agent interface. Discover actions with `python agent.py commands` and `python agent.py schema text.run`. Keep MCP tool names stable. Pass values as structured stdin data. Never interpolate prompt text into executable commands. Keep installation, repair and license decisions out of unattended inference.

Run `pwsh -NoProfile -File tests/Setup.ps1` and `python -B -m unittest discover -s tests`. Use synthetic inputs. Test WinML, WebGPU and native inference separately on Windows. Update the checkout SHA-256 in README.md when Start.ps1 changes. Never change historical release checksums. Do not store user conversations, credentials, machine identifiers, private diagnostics or model files in source control.

## Feature discovery and review

Start with docs/reference/FEATURES.md. Use `python scripts/Build-FeatureInventory.py --search TERM` for JSON discovery.
For interface changes, update the owning registry and run `python scripts/Build-FeatureInventory.py --write-docs` followed by `--check`.
A listed action still requires its runtime permissions. Keep personal data out of schemas and fixtures.
Check for overlapping PRs, preserve unique work and verify failing jobs against the current base before closing obsolete proposals.

## Windows product workflow

Implement user workflows in the desktop app first. Build the Windows x64 GUI and check its behavior before adapting CLI and MCP commands. Then reconcile the declared inputs, side effects, permission checks, results and errors. Rebuild the packaged application and test both transports. Keep existing automation contracts stable.

## Windows release downloads

Publish one Windows x64 EXE for both installation and updates. Use exactly `phi-silica-rtx-app-<version>-x64.exe`. Include the app version once, matching the release tag without its leading `v`. Omit any separate installer or updater version. Never retain an obsolete version in a filename to preserve a URL.

Use the exact release asset URL for every Windows download button in the README, project website and release notes. Refresh SHA256SUMS.txt and any affected manifests. Verify the live buttons by downloading the EXE and comparing its SHA-256 with the approved build. When publishing the shared GitHub Pages site, pin both companion websites to commits containing the current download URLs.
