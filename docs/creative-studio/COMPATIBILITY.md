# Creative & Social Studio: Compatibility (evidence-backed)

Last updated: 2026-12-16. States follow ADR-046. "Verified" means executed
on the Linux evaluation host (HorneroOS/Arch, kernel `7.3.8-arch1-1`);
anything else is source-inspected only. Statuses: `ready-verified`,
`verified with limitations`, `experimental`, `unavailable`, `incompatible`,
and `deferred`.

Headless/CLI integrations (`kdenlive`, `inkscape` headless mode, `blender -b --python`,
vendored `pxl.js`, `ffmpeg` 16 kHz WAV pre-decode + `faster-whisper`) are
host-verified independently of a desktop session. Graphical and live-session
MCPs (`blender` Lab MCP, `gimp`, `krita`, `inkscape` live D-Bus, `obs`, `reaper`)
ship templates for opt-in setup, require a running application session/bridge,
and remain `experimental` until verified end-to-end.

## Creative Studio Integrations

| Integration | App versions (host) | Template / Entry | Status | Evidence |
|---|---|---|---|---|
| Kdenlive MCP (`mcp-kdenlive`, PyPI 0.3.0; source @ `9abcf94`) | Kdenlive `26.12.0`, MLT `7.42.0`, FFmpeg | `mcp/templates/kdenlive/` | `ready-verified` | `diagnose=ready`; editable `.kdenlive` projects + validated renders; sources unchanged; projects reopen; `${CREATIVE_PROJECT_ROOT}` resolved cleanly in Veasel `configured_mcp.v` with XDG Videos default fallback |
| FFmpeg loudnorm / volumedetect | FFmpeg (host system) | None (CLI) | `ready-verified` | fixture `-21.05 -> -15.95 LUFS` (target `-16`), originals unchanged; committed pytest |
| Transcription (`faster-whisper` + `ffmpeg` 16 kHz WAV pre-decode) | `faster-whisper` 1.2.1, Python 3.14, `creative-transcribe` | `creative_project.py` (`decode_wav_16k_mono` / `transcribe`) + dotfiles `creative-transcribe.py` | `ready-verified` | `PyAV >= 15` breaks `faster-whisper 1.2.1` direct audio decoding on Python 3.14; `creative_project.py` and `creative-transcribe` pre-decode all audio inputs via `ffmpeg` to 16 kHz mono `pcm_s16le` WAV first, emitting verified `.srt`/`.ass` deliverables without fabricated captions |
| Blender headless (`-b --python`) | Blender `5.3.1` (EEVEE `BLENDER_EEVEE`) | None (CLI) | `ready-verified` | animated scene + title card saved as `.blend`, rendered, reopened |
| Pixel Art DSL (`pxl-pixel-art`) | Node `>= 22.18` (vendored JS CLI) | `skills/design/pxl-pixel-art/bin/pxl.js` | `ready-verified` | Vendored inside `agent-toolkit` (not a global `pxl` binary on `$PATH`). Veasel Studio Doctor (`studio_doctor.v`) probes the vendored `pxl.js` path + Node version directly. `.px.js` files are edited in `/code` (never passed to `desktop.open_path`) and previewed as rendered PNG/sprite sheets in `/creative` |
| Inkscape MCP (`inkscape-mcp` 2.0.0, headless) | Inkscape `1.4.4` | `mcp/templates/inkscape/` | `ready-verified` (headless) | diagnostics pass; info/validate/objects on real SVG; convert -> PNG verified; source SVG unchanged. Live D-Bus graphical mode remains `experimental` |
| Blender Lab MCP @ `dbbf836` | Blender `5.3.1` | `mcp/templates/blender/` | `experimental` | high-risk Python execution gate (`approval: explicit`, loopback only); interactive graphical session not run |
| GIMP MCP @ `f25a74a` | GIMP `3.2.8` | `mcp/templates/gimp/` | `experimental` | plug-in installed in isolated HOME; requires running graphical GIMP session |
| KritaPilot @ `8a72d0b` | Krita `6.0.5` (upstream tested `5.3.4`) | `mcp/templates/krita/` | `experimental` | major-version gap vs upstream-tested Krita; graphical session not forced |
| OBS MCP (`aaronckj`) @ `599b382` | OBS `33.0.3` (`obs-websocket` v5) | `mcp/templates/obs/` | `experimental` | `dry_run=true` default; recording requires explicit user-started OBS session |
| REAPER MCP @ `b4c0487` | REAPER (installed, opt-in) | `mcp/templates/reaper/` | `experimental` | requires running REAPER + ReaScript bridge on disposable projects only |
| ComfyUI MCP @ `105dca2` | Not installed | None (registry only) | `deferred` | optional; no automatic model downloads |
| PySceneDetect | `scenedetect` 0.7.3 (installed via dotfiles) | None (CLI) | `available` | CPU-only scene boundary indexing |

## Social Studio & X (`xurl`) Provenance & Compatibility

| Integration | Provenance / Revision | Template / Adapter | Status | Notes |
|---|---|---|---|---|
| **`xdevplatform/xurl`** (Official X CLI & MCP bridge) | Upstream repo `https://github.com/xdevplatform/xurl`, pinned commit `fd307f8effa803f8f9963faffadd552402847908` (`server.json` absent upstream at this SHA) | `mcp/registry/x.yaml` + `mcp/templates/x/config.template.json` (`sha256:a6004b441761b76c757a41664726360e619d0aaa8522ab8426b141f419854aba`) | `verified with limitations` | `xurl mcp` stdio bridge keeps OAuth 2.0 PKCE tokens in `~/.xurl/auth.yml` / OS keychain (`secret_store.v`). Consumer X Premium subscriptions do **not** grant X Developer API v2 access (Pay-Per-Use credits required). Binary not pre-installed on the evaluation host; Social Studio gracefully operates in `$0` Draft-Only offline mode until installed and authenticated |
| **Social Studio Offline / Draft-Only** | `social_studio.py` + Veasel `social_*.v` | `skills/social/social-studio/` | `ready-verified` | Brand linter (em-dash/`--` and AI-hype checks), fail-closed `public_source_allowlist`, X cost estimator, Review Inbox state machine, and `<untrusted-social-input>` boundary escaping work offline with `$0` API spend |
| **GitHub Discussions** | `gh` CLI (`2.107.0` on evaluation host) | `SocialPlatformAdapter` (`github-discussions`) | `available` | Tier-1 adapter alongside `x` |
| **Bluesky / Mastodon / LinkedIn / Reddit / Discord / YouTube / Instagram** | `schemas/social-platform.schema.json` | Tier-2 adapter contract | `draft-only` | Graceful Draft-Only fallback without credentials; never fabricates delivery receipts |

## Agent Clients

| Client | Status | Notes |
|---|---|---|
| Veasel (`0.140.0-studios`, Vulpi Desktop + SolidJS TUI + V Core) | `ready-verified` | `/studios`, `/people`, `/creative`, `/social`, `/world` (`creative-studio`), `/mission-control` share one V daemon (`store.v`, `EventBus`), `SEC-01` to `SEC-09` containment, and `veasel studios doctor` |
| Muse / Claude Code / Codex / OpenCode | `verified with limitations` | Standard stdio MCP (`kdenlive-mcp`, `inkscape-mcp`, `xurl mcp`) with workspace-scoped `KDENLIVE_MCP_ALLOWED_ROOTS` |

## Platforms

Linux (`HorneroOS` / Arch rolling) is the verified primary platform (`kdenlive-mcp` is Linux-only upstream).
macOS/Windows degrade cleanly to FFmpeg/Blender-headless paths and Draft-Only Social Studio; no graphical Linux-only MCP parity is claimed on macOS/Windows.
