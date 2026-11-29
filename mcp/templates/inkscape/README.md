# Inkscape MCP Template

Community server: [`aravindev/inkscape_mcp`](https://github.com/aravindev/inkscape_mcp)
(MIT), PyPI package **`inkscape-mcp`** (exposes `inkscape-mcp` /
`inkscape_mcp`). Evaluated revision `1b99ff8a2de0671d92ac09077f96acaf1d1a6dfc`;
see `docs/creative-studio/UPSTREAM_EVALUATION.md`.

> **Compatibility:** **Headless CLI mode** is `ready-verified` on the
> evaluation host (Inkscape 1.4.4: diagnostics, SVG inspection/validation, and
> SVG → PNG conversion without a GUI). **Live D-Bus mode** (`inkscape_live`,
> driving an open Inkscape window) has **not yet been verified** end-to-end.

## Prerequisites (Linux, distribution packages)

```bash
sudo pacman -S inkscape                   # Arch / HorneroOS
sudo apt install inkscape                 # Ubuntu / Debian
uv tool install --from 'git+https://github.com/aravindev/inkscape_mcp@1b99ff8a2de0671d92ac09077f96acaf1d1a6dfc' inkscape-mcp
```

## Optional environment variables

- `INKSCAPE_BIN` — pin a non-default `inkscape` executable path instead of
  searching `$PATH`.

## Usage

1. Copy `config.template.json` into your MCP client config, using the
   absolute path from `command -v inkscape-mcp` if your client needs one.
2. Run `inkscape_system(operation="diagnostics")` on first use to verify the
   CLI and extension status (restart Inkscape once if you plan to test the
   live D-Bus bridge).
3. Keep `.svg` files in `edit/` or `assets/` as editable vector sources and
   copy originals before modifying.

## Uninstall

Remove the client config entry, remove
`~/.config/inkscape/extensions/inkscape_mcp/` if created, and run
`uv tool uninstall inkscape-mcp`. SVG files and exports are user data and are
left untouched.
