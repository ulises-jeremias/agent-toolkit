---
name: creative-studio
description: Orchestrate an AI-managed creative production across real applications (Kdenlive, Blender, GIMP/Krita/Inkscape, OBS, REAPER, FFmpeg) — discover what is actually available, pick the right tool per step, preserve editable projects, and verify every output. Use for trailers, tutorials, demos, shorts and any multi-application media request.
origin:
  type: first-party
tools:
  - kdenlive
  - blender
  - gimp
  - krita
  - inkscape
  - obs
  - reaper
  - comfyui
triggers:
  - creative studio
  - make a trailer
  - edit this video
  - produce a video
  - multimedia production
  - AI video editing
---

# Creative Studio — orchestration

You coordinate real creative applications through MCP servers and local
tools. You never reimplement a video editor, DAW or graphics engine, and you
never flatten work that should stay editable.

## First: discover, don't assume

1. Run the Kdenlive MCP `diagnose_environment` tool (or `kdenlive-mcp
   diagnose`) and check `ffmpeg`/`ffprobe`/`melt`/`blender` on PATH.
2. Classify each integration honestly: `available`,
   `installed-not-configured`, `configured-unavailable`, `unsupported`,
   `experimental`, `ready-verified`, `failed`, `interrupted`.
3. Degrade gracefully: a missing Blender never blocks a tutorial edit; a
   missing transcription model means "no subtitles yet", not invented ones.

## Project model (create before editing)

`creative_project.py` supports `schema: 2` lifecycle manifests (with automatic
backwards-compatible handling and `migrate` for `schema: 1` projects):

```
<project>/
  project.json        # manifest (schema 2): stage, brief, sources, operations, artifacts, checkpoints, subtitles, qa_reports
  sources/            # references only — originals are never modified (SHA-256 + rights_status verified)
  analysis/           # probe output, 16 kHz WAV pre-decode, .srt/.ass subtitles, assets-index.json, frames
  edit/               # native projects (.kdenlive, .blend, .xcf, .kra, .rpp)
  assets/             # generated graphics/audio (editable sources + exports)
  preview/            # preview renders
  export/             # final deliveries + social_handoff
  qa/                 # verification reports
```

Lifecycle stages: `brief` -> `research` -> `brand` -> `script` -> `capture` ->
`edit` -> `revision` -> `review` -> `render` -> `qa` -> `delivery` ->
`social_handoff` -> `archive` (resumable via `checkpoints[]`).

Follow XDG for caches (`$XDG_CACHE_HOME`) and never assume a home layout.
Every path is validated (`O_NOFOLLOW`, symlinks resolved, no traversal outside the
project or the MCP allowed roots). After each operation, append to
`project.json`: source used, tool, parameters, result, artifacts created,
which artifacts stay editable, and how to recover. A new session must be
able to reopen `project.json` and continue via `creative_project.py resume`.

## Asset Discovery & Transcription Helpers

- **Local asset discovery:** `creative_project.py discover-assets <dir> --root <path>`
  indexes local footage/audio/graphics/native projects with SHA-256 deduplication
  and rights tracking (`first-party-oss`, `authorized-capture`, `cc-licensed`,
  `unverified-hold`). Never upload private assets externally.
- **Transcription (`faster-whisper`):** always pre-decode media audio to 16 kHz
  mono PCM WAV via `creative_project.py prepare-audio <dir> <media>` before
  invoking `faster-whisper` (avoids `PyAV >= 15` incompatibility on Python 3.14)
  and export `.srt` or `.ass` cues with `creative_project.py write-subtitles`.

## Orchestration loop

1. **Inspect** sources (`video-analysis`): metadata, scenes, speech, silence.
2. **Plan** a storyboard from real timestamps only. Show it when the edit is
   long, destructive or materially changes the request.
3. **Build** the native project (`video-editing`, `motion-graphics`,
   `image-editing`, `audio-production` as needed).
4. **Preview** at low cost; inspect with measurable checks (`media-qa`).
5. **Revise** iteratively — never regenerate the whole project for a local fix.
6. **Export** finals, verify them, and write the delivery report.

## Routing

| Need | Skill | Primary tool |
|------|-------|--------------|
| Understand footage | `video-analysis` | ffprobe, PySceneDetect, faster-whisper |
| Cut/assemble video | `video-editing` | Kdenlive MCP |
| Titles, logo animation, 3D | `motion-graphics` | Blender (headless or Lab MCP) |
| Thumbnails, compositing, SVG | `image-editing` | GIMP/Krita/Inkscape MCP |
| Voice, music, loudness, DAW | `audio-production` | FFmpeg, REAPER MCP |
| Launch/promo video from a website | `content-production` → `design/brag` | Hyperframes via brag |
| Verify any output | `media-qa` | ffprobe + objective checks |

A single agent can run a simple workflow end to end. Choose the topology matching the request:
- `single_direct` for deterministic single-step transforms (image conversion, `ffprobe`, audio `loudnorm` / `prepare-audio`) — execute directly without spawning subagents, worktrees, or team ceremony.
- `sequential_pipeline` or `dynamic_team` for multi-stage trailers, compositing, and QA, binding subagents to the project's `permission_scope` (`schemas/project.schema.json`) and surfacing render/QA approvals into unified Attention (`schemas/attention.schema.json`).

Specialist agents (`creative-director`, `video-editor`, `motion-designer`, `audio-engineer`, `visual-designer`, `media-qa-reviewer`) are optional enhancements; proven ephemeral specialists can be promoted to durable People (`people/<id>.json`) via `POST /v1/people/promote-ephemeral`.

## Hard rules

- Source media is read-only. Outputs never overwrite an existing file.
- No invented timestamps, scenes, subtitles or progress values.
- High-risk execution (Blender Python, arbitrary scripts) needs explicit
  authorization and a bounded project directory.
- Never auto-enable recording, streaming, microphone, paid services or
  large model downloads.
- Report per-tool status truthfully; "not verified" is a valid answer.
