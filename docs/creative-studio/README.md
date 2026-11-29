# Creative Studio

Portable, local-first creative production for AI agents: real applications
(Kdenlive, Blender, GIMP, Krita, Inkscape, OBS, REAPER, FFmpeg), editable
native projects, evidence-backed verification. HorneroOS Studio is the
flagship environment; nothing here depends on it.

- Architecture: [ADR-046](../adrs/ADR-046-creative-studio-ecosystem.md)
- Upstream evaluation: [UPSTREAM_EVALUATION.md](UPSTREAM_EVALUATION.md)
- Compatibility: [COMPATIBILITY.md](COMPATIBILITY.md)
- Flagship HorneroOS video (prepared): [FLAGSHIP_HORNERO_VIDEO.md](FLAGSHIP_HORNERO_VIDEO.md)
- Skills: `skills/creative/` · Agents: `agents/creative-director` (+5 specialists)
- MCP: `mcp/registry/{kdenlive,blender,gimp,krita,inkscape,obs,reaper,comfyui}.yaml`
- MCP templates: `mcp/templates/{kdenlive,blender,gimp,inkscape,krita,obs,reaper}/`
- Product: `agent-toolkit-creative-studio` (opt-in) · Pack: `packs/creative-studio/`
- Acceptance: `tests/test_creative_studio.py` + `skills/creative/creative-studio/scripts/creative_project.py doctor`

## MCP templates (opt-in)

Only host-verified headless integrations are marked ready; graphical and
live-session MCPs remain experimental until verified end-to-end on the target
host and client (see [COMPATIBILITY.md](COMPATIBILITY.md)):

| Provider | Template | Approval | Mode & host status |
|----------|----------|----------|--------------------|
| `kdenlive` | `mcp/templates/kdenlive/` | `bounded-write` | Headless/CLI MCP — `ready-verified` on Linux |
| `inkscape` | `mcp/templates/inkscape/` | `bounded-write` | Headless CLI mode `ready-verified`; live D-Bus mode unverified |
| `blender` | `mcp/templates/blender/` | `explicit` (high risk) | Headless `blender -b --python` verified; Lab MCP experimental |
| `gimp` | `mcp/templates/gimp/` | `bounded-write` | Graphical GIMP 3.2 session required — `experimental` |
| `krita` | `mcp/templates/krita/` | `bounded-write` | Graphical Krita session required (Krita 6 unverified) — `experimental` |
| `obs` | `mcp/templates/obs/` | `explicit` | Running OBS + `obs-websocket` v5 (`dry_run=true`) — `experimental` |
| `reaper` | `mcp/templates/reaper/` | `bounded-write` (opt-in proprietary) | Running REAPER + ReaScript Lua bridge — `experimental` |

`comfyui` (`mcp/registry/comfyui.yaml`) stays `deferred` with no bundled
template.

## Quick start

```bash
# 1. System tools (example: Arch/HorneroOS)
sudo pacman -S kdenlive mlt ffmpeg blender
# 2. Pinned Kdenlive MCP server (requires uv/uvx)
uv tool install --from 'git+https://github.com/mhbxyz/kdenlive-mcp@9abcf9474a434f2e00a9c458f0ff70c92fbc16d8' mcp-kdenlive
kdenlive-mcp diagnose
# 3. New project
python3 skills/creative/creative-studio/scripts/creative_project.py init ~/Videos/my-trailer
python3 skills/creative/creative-studio/scripts/creative_project.py add-source ~/Videos/my-trailer /path/clip.mp4
# 4. Point your MCP client at mcp/templates/kdenlive/ with
#    KDENLIVE_MCP_ALLOWED_ROOTS=~/Videos/my-trailer and ask for an edit.
# The bundled MCP config launches the same immutable upstream revision via uvx.
```

## Contributor map

| Change | Where |
|--------|-------|
| New creative skill | `skills/creative/<name>/SKILL.md` + product + catalogs (checklist: `docs/SKILL_INTEGRATION_CHECKLIST.md`) |
| New MCP integration | `mcp/registry/<id>.yaml` + `mcp/templates/<id>/` + evaluation row in `UPSTREAM_EVALUATION.md` |
| New application dependency | Product `requires.executables` here; OS packages belong to HorneroOS/workstation, not this repo |
| HorneroOS Studio behaviour | `HorneroOS/hornero` (catalogue + `horneroctl studio`) — never duplicated here |
| Veasel marketplace entry | `veasel-labs/agent-toolkit` registry, by reference after review |

## Disable / uninstall

Remove the product with the normal Agent Toolkit uninstall flow, delete MCP
client entries, and `uv tool uninstall mcp-kdenlive`. Creative projects,
native editor files and backups are user data and are never deleted by
uninstall.
