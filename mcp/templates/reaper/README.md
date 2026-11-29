# REAPER MCP Template

Community server: [`danishaft/reaper-mcp`](https://github.com/danishaft/reaper-mcp)
(MIT), PyPI package **`danishaft-reaper-mcp`** (provides `reaper-mcp`,
`reaper-mcp-cli`, and `reaper-mcp-install`). Evaluated revision
`b4c0487010ff5d5033ce37484da6a56b9c6a8f27`; see
`docs/creative-studio/UPSTREAM_EVALUATION.md`.

> **Opt-in proprietary software & experimental (not yet verified end-to-end):**
> REAPER itself is proprietary software — explicit user opt-in and licensing
> apply; never install or license REAPER automatically. Work only on copied or
> disposable `.rpp` sessions inside `${CREATIVE_PROJECT_ROOT}`; personal
> hardware and audio routing stay in local REAPER configuration.

## Prerequisites

```bash
# Requires an existing user-licensed REAPER installation
uv tool install --from 'git+https://github.com/danishaft/reaper-mcp@b4c0487010ff5d5033ce37484da6a56b9c6a8f27' danishaft-reaper-mcp
reaper-mcp-install                        # installs ReaScript Lua bridge
```

## Required environment variables (allowlist containment)

`danishaft-reaper-mcp` parses `list[Path]` allowlist settings as JSON arrays
(all allowlists default to empty when unset):

- `REAPER_MCP_ALLOWED_MEDIA_SOURCE_ROOTS` — JSON array of source audio roots
  (`["${CREATIVE_PROJECT_ROOT}"]`)
- `REAPER_MCP_ALLOWED_PROJECT_ROOTS` — JSON array of `.rpp` project roots
  (`["${CREATIVE_PROJECT_ROOT}"]`)
- `REAPER_MCP_ALLOWED_RENDER_ROOTS` — JSON array of WAV render output roots
  (`["${CREATIVE_PROJECT_ROOT}"]`)
- `REAPER_MCP_ALLOWED_AUDIO_ROOTS` — JSON array of audio analysis roots
  (`["${CREATIVE_PROJECT_ROOT}"]`)

Optional: `REAPER_MCP_TOOL_PROFILE` (`minimal` default; `production`, `midi`,
`mixing`, `full`), `REAPER_MCP_BRIDGE_DIR`.

## Usage

1. In REAPER, load and run `reaper_mcp_bridge.lua` via
   **Actions → Show action list → New action → Load ReaScript**, then verify
   the bridge with `reaper-mcp-cli health`.
2. Copy `config.template.json` into your MCP client config, replacing
   `${CREATIVE_PROJECT_ROOT}` with your project directory and using the
   absolute path from `command -v reaper-mcp` if your client needs one.
3. Keep `.rpp` files in `edit/` as the editable DAW source.

## Uninstall

Remove the client config entry, remove `reaper_mcp_bridge.lua` from REAPER's
scripts directory if wanted, and run `uv tool uninstall danishaft-reaper-mcp`.
`.rpp` projects and audio files are user data and are left untouched.
