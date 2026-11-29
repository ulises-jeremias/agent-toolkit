# Krita MCP Template

Community server: [`jowinjohnchemban/kritapilot`](https://github.com/jowinjohnchemban/kritapilot)
(MIT), PyPI package **`kritapilot`** (do **not** use the unrelated
`krita-mcp` PyPI package). Evaluated revision
`8a72d0bb7e7d6a6f2da036161ea006bb6fbb189c`; fallback `SanSaSane/krita-mcp`
(CC0). See `docs/creative-studio/UPSTREAM_EVALUATION.md`.

> **Experimental (not yet verified end-to-end):** Upstream tests against
> Krita 5.3.4; Krita 6.x compatibility is **unverified** (the evaluation host
> has Krita 6.0.4.1 — do not force or claim Krita 6 support without upstream
> or host evidence). Requires a running graphical Krita session with the AI
> Bridge (MCP) plug-in enabled; loopback only (`127.0.0.1` + token),
> workspace-scoped (`~/KritaMCP` by default), with no code-execution tool.

## Prerequisites

```bash
# Close Krita before installing the Python plug-in
uv tool install --from 'git+https://github.com/jowinjohnchemban/kritapilot@8a72d0bb7e7d6a6f2da036161ea006bb6fbb189c' kritapilot
kritapilot install                        # installs Krita Python plug-in
# Start Krita, enable Settings > Dockers > AI Bridge (MCP), then verify:
kritapilot doctor
```

## Usage

1. Confirm your installed Krita version matches a supported release before
   connecting.
2. Copy `config.template.json` into your MCP client config, using the
   absolute path from `command -v kritapilot` if your client needs one.
3. Work on copies in `edit/`; keep `.kra` as the layered editable source.

## Uninstall

Remove the client config entry, remove the `kritapilot_plugin` files from
Krita's `pykrita` folder, and run `uv tool uninstall kritapilot`. `.kra` files
and exports are user data and are left untouched.
