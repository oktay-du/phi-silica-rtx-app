# Phi Silica RTX on Debian

Install the downloaded package from its containing directory. APT resolves the listed runtime dependencies.

```sh
sudo apt install ./phi-silica-rtx_1.2.16-3_all.deb
phi-silica-rtx commands
```

For an MCP client, configure `/usr/bin/phi-silica-rtx` as the command and `mcp` as the only argument. This launches the server over standard input and output. No daemon runs at boot.

This Linux adapter talks to an existing local Chat Completions service. Test a request with `phi-silica-rtx call models.chat '{"prompt":"Hello","port":8080,"confirm":true}'`. To allow this action over MCP, set `PHI_ALLOW=models.chat` in the server environment and confirm the individual call. `PHI_V1_MODEL_PORT` configures the shared model actions. The adapter does not install Windows components, run native Phi Silica, repair services or include a model.

## Build from this checkout

Use a clean Git checkout on Linux with Python 3.11 or newer, Git and dpkg-dev. Run as an ordinary user. Use an empty destination and install the listed package dependencies before running the isolated CLI and MCP check.

```sh
python3 -IB packaging-deb/build.py dist
python3 -IB packaging-deb/check.py dist/phi-silica-rtx_1.2.16-3_all.deb
```

Use `sudo apt remove phi-silica-rtx` to remove the package. Your account's settings and data remain on disk.
