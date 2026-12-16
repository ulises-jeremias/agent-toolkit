# Creative & Social Studio Team Template

Reusable `agent-toolkit/person@1` declarations and `agent-toolkit/people-bindings@1`
role bindings for Creative Studio and Social Studio.

## Primary Collaborators

- `creative-director.json` — Production lead (brief, storyboard, native project quality, Creative-to-Social handoff)
- `community-manager.json` — Social Studio lead (brand voice, intent stack, Review Inbox, X / Draft-Only, metrics)

## Specialist Collaborators

- `video-editor.json` — Kdenlive/MLT/FFmpeg timeline editing
- `motion-designer.json` — Blender motion graphics & title sequences
- `audio-engineer.json` — Loudness, cleanup, REAPER/OBS workflows
- `visual-designer.json` — GIMP/Krita/Inkscape/PXL graphics & thumbnails
- `media-qa-reviewer.json` — Objective FFprobe/LUFS/frame/reopen verification

## Usage

Copy desired templates into `<workspace>/people/` (and merge `bindings.yaml`
into `<workspace>/people/bindings.yaml`), review `preferred_provider` /
`preferred_model` / `budget` settings, and validate with:

```bash
python3 scripts/workspace/validate-people.py --workspace <workspace>
```
