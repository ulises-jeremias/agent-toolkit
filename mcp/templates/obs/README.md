# OBS Studio MCP Template

Community server: [`aaronckj/obs-studio-mcp`](https://github.com/aaronckj/obs-studio-mcp)
(MIT). Evaluated revision `599b382d97ab554bc21951b725bef3faf3085779`; see
`docs/creative-studio/UPSTREAM_EVALUATION.md`.

> **Explicit approval & experimental (not yet verified end-to-end):** Talks to
> `obs-websocket` v5 built into OBS 28+ on loopback (`127.0.0.1`) only. Every
> mutating tool supports `dry_run=true` — preview first. **Never** start
> recording, streaming, or microphone capture without an explicit user action
> for that session. On Wayland, screen capture goes through the
> `xdg-desktop-portal`.

## Prerequisites (Linux, distribution packages)

```bash
sudo pacman -S obs-studio                 # Arch / HorneroOS
sudo apt install obs-studio               # Ubuntu / Debian
uv tool install --from 'git+https://github.com/aaronckj/obs-studio-mcp@599b382d97ab554bc21951b725bef3faf3085779' obs-studio-mcp
```

## Required environment variables

- `OBS_MCP_PASSWORD` — `obs-websocket` v5 password (default `env` secret
  backend; set in your shell or secret manager and never commit real values).
- `OBS_MCP_HOST` — loopback host (`127.0.0.1` in the template).
- `OBS_MCP_PORT` — `obs-websocket` port (default `4455`).

Alternative secret backends supported upstream: `OBS_MCP_SECRETS=file`
(`~/.config/obs-studio-mcp/credentials.json`, mode `0600`) or `vaultproxy`.

## Usage

1. In OBS Studio, enable **Tools → WebSocket Server Settings** (port `4455`,
   set a password).
2. Export `OBS_MCP_PASSWORD` in your environment before launching the client.
3. Copy `config.template.json` into your MCP client config, using the
   absolute path from `command -v obs-studio-mcp` if your client needs one.

## Uninstall

Remove the client config entry, unset `OBS_MCP_PASSWORD`, and run
`uv tool uninstall obs-studio-mcp`. OBS scenes, profiles, and recordings are
user data and are left untouched.
