# GIMP MCP Template

Community server: [`gimp-mcp/gimp-mcp`](https://github.com/gimp-mcp/gimp-mcp)
(GPL-3.0), PyPI package **`gimp-mcp-plugin`** (provides the `gimp-mcp-server`
and `gimp-mcp-plugin` commands). Evaluated revision
`f25a74a5ced0586adb49d64692f4f465a391404c`; see
`docs/creative-studio/UPSTREAM_EVALUATION.md`.

> **Experimental (not yet verified end-to-end):** Targets GIMP 3.2.x and
> requires a running graphical GIMP session with the MCP plug-in socket server
> started inside GIMP. Work on copies inside your creative project (`edit/`)
> and preserve `.xcf` as the layered editable source.

## Prerequisites (Linux, distribution packages)

```bash
sudo pacman -S gimp                       # Arch / HorneroOS (GIMP 3.2.x)
sudo apt install gimp                     # Ubuntu / Debian (GIMP 3.2.x)
uv tool install --from 'git+https://github.com/gimp-mcp/gimp-mcp@f25a74a5ced0586adb49d64692f4f465a391404c' gimp-mcp-plugin
gimp-mcp-plugin install-plugin            # restart GIMP afterward
```

## Optional environment variables

- `GIMP_MCP_PORT` — loopback socket port matching GIMP's
  **Tools → MCP → MCP Server Settings** (default `9877`).
- `GIMP_MCP_TIMEOUT` — command timeout in seconds.

## Usage

1. Launch GIMP, then start the plug-in server via
   **Tools → MCP → Start MCP Server**.
2. Copy `config.template.json` into your MCP client config, using the
   absolute path from `command -v gimp-mcp-server` if your client needs one.
3. Work on copies in `edit/`; keep `.xcf` as the editable source and export
   flattened deliverables to `assets/` or `export/`.

## Uninstall

Remove the client config entry, remove the installed plug-in from GIMP's user
`plug-ins` directory (e.g. `~/.config/GIMP/3.2/plug-ins/`), and run
`uv tool uninstall gimp-mcp-plugin`. `.xcf` files and exports are user data
and are left untouched.
