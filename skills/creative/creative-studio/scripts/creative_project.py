#!/usr/bin/env python3
"""Creative project scaffold, v2 lifecycle manifest, media helpers and doctor.

Implements the portable project/artifact model used by Creative Studio:
sources are referenced (never copied or modified), generated artifacts live in
dedicated directories, every operation is appended to project.json with tool
provenance so an interrupted session can resume, and schema: 1 projects are
handled/migrated cleanly without breaking existing contracts.

Usage:
  creative_project.py init <dir> [--name NAME] [--schema 1|2] [--stage STAGE]
  creative_project.py migrate <dir>
  creative_project.py add-source <dir> <media-path> [--rights STATUS] [--license SPDX] [--origin-repo REPO] [--origin-url URL] [--probe]
  creative_project.py log-op <dir> --tool TOOL --action TEXT [--stage STAGE] [--status STATUS] [--artifact PATH]...
  creative_project.py stage <dir> <stage> [--summary TEXT] [--hint TEXT]
  creative_project.py resume <dir> [--json]
  creative_project.py status <dir>
  creative_project.py discover-assets <dir> [--root PATH]... [--max-files N] [--json]
  creative_project.py prepare-audio <dir> <input-media> [--output PATH]
  creative_project.py write-subtitles <dir> --segments JSON_PATH [--format srt|ass] [--output PATH] [--language LANG] [--model MODEL]
  creative_project.py doctor [--json]
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

SCHEMA = 2
DIRS = ("sources", "analysis", "edit", "assets", "preview", "export", "qa")
STAGES = (
    "brief",
    "research",
    "brand",
    "script",
    "capture",
    "edit",
    "revision",
    "review",
    "render",
    "qa",
    "delivery",
    "social_handoff",
    "archive",
)
RIGHTS_STATUSES = (
    "first-party-oss",
    "authorized-capture",
    "cc-licensed",
    "unverified-hold",
)
SKIP_DISCOVERY_DIRS = frozenset(
    {
        ".git",
        "node_modules",
        ".venv",
        "venv",
        "target",
        "dist",
        "build",
        "__pycache__",
        ".pytest_cache",
    }
)
MEDIA_EXTENSIONS: dict[str, str] = {
    ".mp4": "video",
    ".mkv": "video",
    ".mov": "video",
    ".webm": "video",
    ".avi": "video",
    ".wav": "audio",
    ".mp3": "audio",
    ".flac": "audio",
    ".ogg": "audio",
    ".m4a": "audio",
    ".png": "image",
    ".jpg": "image",
    ".jpeg": "image",
    ".webp": "image",
    ".svg": "vector",
    ".kdenlive": "native-project",
    ".blend": "native-project",
    ".kra": "native-project",
    ".xcf": "native-project",
    ".rpp": "native-project",
    ".aup3": "native-project",
}
TOOLS = {
    "kdenlive": ("kdenlive", ["--version"]),
    "melt": ("melt", ["--version"]),
    "ffmpeg": ("ffmpeg", ["-version"]),
    "ffprobe": ("ffprobe", ["-version"]),
    "blender": ("blender", ["--version"]),
    "gimp": ("gimp", ["--version"]),
    "krita": ("krita", ["--version"]),
    "inkscape": ("inkscape", ["--version"]),
    "obs": ("obs", ["--version"]),
    "reaper": ("reaper", ["-h"]),
    "kdenlive-mcp": ("kdenlive-mcp", ["--version"]),
}


def now() -> str:
    return datetime.now(timezone.utc).isoformat()


def manifest_path(root: Path) -> Path:
    return root / "project.json"


def _reject_symlink_path(path: Path, label: str = "path") -> None:
    if path.is_symlink():
        raise SystemExit(f"symlinked {label} rejected: {path}")


def migrate_manifest(data: dict[str, Any]) -> dict[str, Any]:
    """Upgrade a schema: 1 manifest in memory to schema: 2 without losing fields."""
    upgraded = dict(data)
    schema_ver = int(upgraded.get("schema", 1))
    if schema_ver < 2:
        upgraded["schema"] = 2
    upgraded.setdefault("stage", "brief")
    upgraded.setdefault("sources", [])
    upgraded.setdefault("operations", [])
    upgraded.setdefault("artifacts", [])
    upgraded.setdefault("native_projects", [])
    upgraded.setdefault("subtitles", [])
    upgraded.setdefault("qa_reports", [])
    if "checkpoints" not in upgraded:
        upgraded["checkpoints"] = [
            {
                "at": upgraded.get("updated") or upgraded.get("created") or now(),
                "stage": upgraded["stage"],
                "summary": "Migrated from schema 1 manifest" if schema_ver < 2 else "Initialized",
            }
        ]
    return upgraded


def load(root: Path, *, auto_normalize: bool = True) -> dict[str, Any]:
    p = manifest_path(root)
    _reject_symlink_path(p, "manifest")
    if not p.is_file():
        raise SystemExit(f"no creative project at {root} (run init first)")
    data = json.loads(p.read_text(encoding="utf-8"))
    if auto_normalize and int(data.get("schema", 1)) == 1:
        return migrate_manifest(data)
    return data


def save(root: Path, data: dict[str, Any]) -> None:
    p = manifest_path(root)
    _reject_symlink_path(p, "manifest")
    tmp = root / ".project.json.tmp"
    _reject_symlink_path(tmp, "temp manifest")
    tmp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, p)


def contained(root: Path, target: Path) -> Path:
    """Resolve symlinks and refuse paths escaping the project root."""
    root_resolved = root.resolve()
    resolved = target.resolve()
    if resolved != root_resolved and root_resolved not in resolved.parents:
        raise SystemExit(f"path escapes project root: {target}")
    return resolved


def _open_nofollow_read(path: Path):
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0)
    try:
        fd = os.open(path, flags)
    except OSError as exc:
        raise SystemExit(f"cannot open source safely ({path}): {exc}") from exc
    return os.fdopen(fd, "rb")


def sha256_head(path: Path, limit: int = 1 << 20) -> str:
    h = hashlib.sha256()
    with _open_nofollow_read(path) as f:
        h.update(f.read(limit))
    return h.hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with _open_nofollow_read(path) as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def _probe_media_metadata(media: Path) -> dict[str, Any] | None:
    ffprobe = shutil.which("ffprobe")
    if not ffprobe:
        return None
    try:
        proc = subprocess.run(
            [
                ffprobe,
                "-v",
                "error",
                "-print_format",
                "json",
                "-show_format",
                "-show_streams",
                str(media),
            ],
            capture_output=True,
            text=True,
            timeout=20,
        )
        if proc.returncode != 0 or not proc.stdout.strip():
            return None
        parsed = json.loads(proc.stdout)
        fmt = parsed.get("format") or {}
        streams = parsed.get("streams") or []
        return {
            "format_name": fmt.get("format_name"),
            "duration_sec": float(fmt["duration"]) if fmt.get("duration") else None,
            "stream_count": len(streams),
            "codecs": [s.get("codec_name") for s in streams if s.get("codec_name")],
        }
    except Exception:  # noqa: BLE001 - optional metadata enrichment must not break add-source
        return None


def cmd_init(args: argparse.Namespace) -> None:
    root = Path(args.dir).resolve()
    if manifest_path(root).exists():
        raise SystemExit(f"project already exists at {root}")
    for d in DIRS:
        (root / d).mkdir(parents=True, exist_ok=True)
    ts = now()
    schema_ver = getattr(args, "schema", SCHEMA)
    stage = getattr(args, "stage", "brief") or "brief"
    if schema_ver == 1:
        data: dict[str, Any] = {
            "schema": 1,
            "name": args.name or root.name,
            "created": ts,
            "updated": ts,
            "sources": [],
            "operations": [],
            "artifacts": [],
        }
    else:
        data = {
            "schema": 2,
            "name": args.name or root.name,
            "created": ts,
            "updated": ts,
            "stage": stage,
            "sources": [],
            "operations": [],
            "artifacts": [],
            "native_projects": [],
            "subtitles": [],
            "checkpoints": [
                {
                    "at": ts,
                    "stage": stage,
                    "summary": "Project initialized",
                    "resume_hint": "Add immutable sources and record brief/storyboard.",
                }
            ],
            "qa_reports": [],
        }
    save(root, data)
    print(f"created creative project at {root} (schema {schema_ver})")


def cmd_migrate(args: argparse.Namespace) -> None:
    root = Path(args.dir).resolve()
    raw = load(root, auto_normalize=False)
    before = int(raw.get("schema", 1))
    migrated = migrate_manifest(raw)
    migrated["updated"] = now()
    save(root, migrated)
    print(f"migrated creative project at {root} (schema {before} -> {migrated['schema']})")


def cmd_add_source(args: argparse.Namespace) -> None:
    root = Path(args.dir).resolve()
    data = load(root, auto_normalize=False)
    raw_media = Path(args.media)
    _reject_symlink_path(raw_media, "source")
    media = raw_media.resolve()
    if not media.is_file():
        raise SystemExit(f"source does not exist: {media}")
    st = media.stat()
    entry: dict[str, Any] = {
        "path": str(media),
        "size": st.st_size,
        "mtime_ns": st.st_mtime_ns,
        "sha256": sha256_file(media),
        "added": now(),
        "note": "referenced only; never modified in place",
    }
    rights = getattr(args, "rights", None)
    if rights:
        entry["rights_status"] = rights
    if getattr(args, "license", None):
        entry["license"] = args.license
    if getattr(args, "origin_repo", None):
        entry["origin_repo"] = args.origin_repo
    if getattr(args, "origin_url", None):
        entry["origin_commit_or_url"] = args.origin_url
    media_type = MEDIA_EXTENSIONS.get(media.suffix.lower())
    if media_type:
        entry["media_type"] = media_type
    if getattr(args, "probe", False):
        probe_info = _probe_media_metadata(media)
        if probe_info:
            entry["probe"] = probe_info

    data["sources"].append(entry)
    data["updated"] = now()
    save(root, data)
    print(f"added source {media} ({st.st_size} bytes)")


def cmd_log_op(args: argparse.Namespace) -> None:
    root = Path(args.dir).resolve()
    data = load(root, auto_normalize=False)
    artifacts = []
    for a in args.artifact or []:
        p = Path(a)
        if not p.is_absolute():
            p = root / p
        artifacts.append(str(contained(root, p)))
    op: dict[str, Any] = {
        "at": now(),
        "tool": args.tool,
        "action": args.action,
        "status": args.status,
        "artifacts": artifacts,
    }
    if getattr(args, "stage", None):
        op["stage"] = args.stage
    data["operations"].append(op)
    data["artifacts"].extend(artifacts)
    data["updated"] = now()
    save(root, data)
    print(f"logged: {args.tool} — {args.action} ({args.status})")


def cmd_stage(args: argparse.Namespace) -> None:
    root = Path(args.dir).resolve()
    data = migrate_manifest(load(root, auto_normalize=False))
    ts = now()
    data["stage"] = args.stage
    data["updated"] = ts
    checkpoint: dict[str, Any] = {
        "at": ts,
        "stage": args.stage,
        "summary": args.summary or f"Entered stage {args.stage}",
    }
    if args.hint:
        checkpoint["resume_hint"] = args.hint
    data.setdefault("checkpoints", []).append(checkpoint)
    save(root, data)
    print(f"stage: {args.stage} ({checkpoint['summary']})")


def cmd_resume(args: argparse.Namespace) -> None:
    root = Path(args.dir).resolve()
    data = load(root)
    problems, warnings = verify_sources(data, root=root)
    checkpoints = data.get("checkpoints") or []
    latest_checkpoint = checkpoints[-1] if checkpoints else None
    summary = {
        "schema": data.get("schema", 1),
        "name": data.get("name") or data.get("title") or root.name,
        "stage": data.get("stage", "brief"),
        "updated": data.get("updated") or data.get("updated_at") or "",
        "sources_count": len(data.get("sources", [])),
        "operations_count": len(data.get("operations", [])),
        "artifacts_count": len(data.get("artifacts", [])),
        "latest_checkpoint": latest_checkpoint,
        "warnings": warnings,
        "problems": problems,
    }
    if args.json:
        print(json.dumps(summary, indent=2))
    else:
        print(f"resume: {summary['name']} (schema={summary['schema']}, stage={summary['stage']})")
        if latest_checkpoint:
            print(f"checkpoint: {latest_checkpoint['stage']} — {latest_checkpoint['summary']}")
        for w in warnings:
            print(f"WARN {w}")
        for p in problems:
            print(f"FAIL {p}")
    if problems:
        raise SystemExit(1)


def _resolve_source_path(
    entry: dict[str, Any], root: Path | None
) -> tuple[Path | None, str | None]:
    raw_path = entry.get("path") or entry.get("rel_path")
    if not isinstance(raw_path, str) or not raw_path.strip():
        return None, "source entry missing path or rel_path"
    candidate = Path(raw_path)
    if not candidate.is_absolute():
        if root is None:
            return candidate, None
        joined = root / candidate
        if joined.is_symlink():
            return None, f"source is a symlink (rejected): {joined}"
        root_resolved = root.resolve()
        resolved = joined.resolve()
        if resolved != root_resolved and root_resolved not in resolved.parents:
            return None, f"source rel_path escapes project root: {raw_path}"
        return joined, None
    return candidate, None


def verify_sources(data: dict[str, Any], root: Path | None = None) -> tuple[list[str], list[str]]:
    problems = []
    warnings = []
    for s in data.get("sources") or []:
        p, err = _resolve_source_path(s, root)
        if err or p is None:
            problems.append(err or "invalid source entry")
            continue
        if p.is_symlink():
            problems.append(f"source is a symlink (rejected): {p}")
            continue
        if not p.is_file():
            problems.append(f"source missing: {p}")
            continue
        st = p.stat()
        expected_size = s.get("size")
        expected_mtime = s.get("mtime_ns")
        if (expected_size is not None and st.st_size != expected_size) or (
            expected_mtime is not None and st.st_mtime_ns != expected_mtime
        ):
            problems.append(f"source changed since add: {p}")
            continue
        expected_hash = s.get("sha256")
        if expected_hash and sha256_file(p) != expected_hash:
            problems.append(f"source content changed since add: {p}")
            continue
        legacy_hash = s.get("sha256_head_1mb")
        if legacy_hash:
            if sha256_head(p) != legacy_hash:
                problems.append(f"source content changed since add: {p}")
                continue
            warnings.append(f"source has only a first-MiB digest: {p}")
        elif not expected_hash:
            warnings.append(f"source has no content digest: {p}")
    return problems, warnings


def cmd_status(args: argparse.Namespace) -> None:
    root = Path(args.dir).resolve()
    raw = load(root, auto_normalize=False)
    schema_ver = raw.get("schema", 1)
    stage = raw.get("stage", "legacy-v1")
    name = raw.get("name") or raw.get("title") or root.name
    updated = raw.get("updated") or raw.get("updated_at") or ""
    print(f"project: {name}  schema: {schema_ver}  stage: {stage}  updated: {updated}")
    print(
        f"sources: {len(raw.get('sources', []))}  operations: {len(raw.get('operations', []))}  "
        f"artifacts: {len(raw.get('artifacts', []))}"
    )
    problems, warnings = verify_sources(raw, root=root)
    for warning in warnings:
        print(f"WARN {warning}")
    if problems:
        for p in problems:
            print(f"FAIL {p}")
        raise SystemExit(1)
    if warnings:
        print(
            f"source metadata verified; {len(warnings)} source digest(s) need stronger verification"
        )
    else:
        print("source content verified: OK")


def decode_wav_16k_mono(input_media: Path, output_wav: Path) -> Path:
    """Pre-decode media audio to 16 kHz mono PCM WAV via ffmpeg for faster-whisper (PyAV >= 15 compat)."""
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        raise SystemExit("ffmpeg not found on PATH (required for 16 kHz WAV pre-decode)")
    _reject_symlink_path(input_media, "input media")
    if not input_media.is_file():
        raise SystemExit(f"input media not found: {input_media}")
    _reject_symlink_path(output_wav, "output wav")
    output_wav.parent.mkdir(parents=True, exist_ok=True)
    proc = subprocess.run(
        [
            ffmpeg,
            "-hide_banner",
            "-loglevel",
            "error",
            "-y",
            "-i",
            str(input_media),
            "-vn",
            "-ac",
            "1",
            "-ar",
            "16000",
            "-c:a",
            "pcm_s16le",
            str(output_wav),
        ],
        capture_output=True,
        text=True,
        timeout=300,
    )
    if proc.returncode != 0:
        raise SystemExit(f"ffmpeg 16 kHz WAV decode failed: {proc.stderr.strip()}")
    return output_wav


def cmd_prepare_audio(args: argparse.Namespace) -> None:
    root = Path(args.dir).resolve()
    load(root, auto_normalize=False)
    input_media = Path(args.input_media).resolve()
    if args.output:
        out = Path(args.output)
        if not out.is_absolute():
            out = root / out
    else:
        out = root / "analysis" / f"{input_media.stem}_16k_mono.wav"
    out = contained(root, out)
    decode_wav_16k_mono(input_media, out)
    print(f"decoded 16 kHz mono WAV: {out}")


def _fmt_srt_time(seconds: float) -> str:
    ms_total = max(0, int(round(seconds * 1000)))
    hrs, rem = divmod(ms_total, 3600000)
    mins, rem = divmod(rem, 60000)
    secs, ms = divmod(rem, 1000)
    return f"{hrs:02d}:{mins:02d}:{secs:02d},{ms:03d}"


def _fmt_ass_time(seconds: float) -> str:
    cs_total = max(0, int(round(seconds * 100)))
    hrs, rem = divmod(cs_total, 360000)
    mins, rem = divmod(rem, 6000)
    secs, cs = divmod(rem, 100)
    return f"{hrs:d}:{mins:02d}:{secs:02d}.{cs:02d}"


def segments_to_srt(segments: list[dict[str, Any]]) -> str:
    if not segments:
        raise ValueError(
            "refusing to generate subtitles from empty segments (no fabricated captions)"
        )
    blocks = []
    for idx, seg in enumerate(segments, start=1):
        start = float(seg["start"])
        end = float(seg["end"])
        text = str(seg["text"]).strip()
        if end < start or not text:
            raise ValueError(f"invalid subtitle segment at index {idx}")
        blocks.append(f"{idx}\n{_fmt_srt_time(start)} --> {_fmt_srt_time(end)}\n{text}\n")
    return "\n".join(blocks)


def segments_to_ass(
    segments: list[dict[str, Any]], title: str = "Creative Studio Subtitles"
) -> str:
    if not segments:
        raise ValueError(
            "refusing to generate subtitles from empty segments (no fabricated captions)"
        )
    header = (
        "[Script Info]\n"
        f"Title: {title}\n"
        "ScriptType: v4.00+\n"
        "WrapStyle: 0\n"
        "ScaledBorderAndShadow: yes\n"
        "PlayResX: 1920\n"
        "PlayResY: 1080\n\n"
        "[V4+ Styles]\n"
        "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, "
        "BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, "
        "BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n"
        "Style: Default,Sans,54,&H00FFFFFF,&H000000FF,&H00101010,&H80000000,-1,0,0,0,"
        "100,100,0,0,1,2,1,2,40,40,48,1\n\n"
        "[Events]\n"
        "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
    )
    events = []
    for idx, seg in enumerate(segments, start=1):
        start = float(seg["start"])
        end = float(seg["end"])
        text = str(seg["text"]).strip().replace("\n", "\\N")
        if end < start or not text:
            raise ValueError(f"invalid subtitle segment at index {idx}")
        events.append(
            f"Dialogue: 0,{_fmt_ass_time(start)},{_fmt_ass_time(end)},Default,,0,0,0,,{text}"
        )
    return header + "\n".join(events) + "\n"


def cmd_write_subtitles(args: argparse.Namespace) -> None:
    root = Path(args.dir).resolve()
    data = migrate_manifest(load(root, auto_normalize=False))
    seg_path = Path(args.segments).resolve()
    _reject_symlink_path(seg_path, "segments json")
    segments = json.loads(seg_path.read_text(encoding="utf-8"))
    if not isinstance(segments, list):
        raise SystemExit("segments JSON must be a list of {start, end, text} objects")
    fmt = args.format
    rendered = (
        segments_to_srt(segments) if fmt == "srt" else segments_to_ass(segments, title=data["name"])
    )
    if args.output:
        out = Path(args.output)
        if not out.is_absolute():
            out = root / out
    else:
        out = root / "analysis" / f"subtitles.{fmt}"
    out = contained(root, out)
    _reject_symlink_path(out, "subtitle output")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(rendered, encoding="utf-8")
    data.setdefault("subtitles", []).append(
        {
            "format": fmt,
            "path": str(out),
            "language": args.language,
            "generator": "faster-whisper",
            "model": args.model,
            "verified": True,
        }
    )
    data["artifacts"].append(str(out))
    data["updated"] = now()
    save(root, data)
    print(f"wrote {fmt} subtitles ({len(segments)} cue(s)): {out}")


def discover_assets(
    scan_roots: list[Path],
    *,
    max_files: int = 500,
    default_rights: str = "unverified-hold",
) -> list[dict[str, Any]]:
    """Bounded local asset discovery with symlink refusal and SHA-256 deduplication."""
    seen_hashes: dict[str, str] = {}
    items: list[dict[str, Any]] = []
    for base in scan_roots:
        if not base.exists() or base.is_symlink() or not base.is_dir():
            continue
        for cur_root, dirs, files in os.walk(base, followlinks=False):
            dirs[:] = sorted(
                d
                for d in dirs
                if d not in SKIP_DISCOVERY_DIRS and not (Path(cur_root) / d).is_symlink()
            )
            for fname in sorted(files):
                if len(items) >= max_files:
                    return items
                fpath = Path(cur_root) / fname
                if fpath.is_symlink() or not fpath.is_file():
                    continue
                suffix = fpath.suffix.lower()
                is_pxl = fpath.name.endswith(".px.js")
                media_type = "pxl" if is_pxl else MEDIA_EXTENSIONS.get(suffix)
                if not media_type:
                    continue
                st = fpath.stat()
                digest = sha256_file(fpath)
                duplicate_of = seen_hashes.get(digest)
                if not duplicate_of:
                    seen_hashes[digest] = str(fpath)
                items.append(
                    {
                        "path": str(fpath.resolve()),
                        "filename": fpath.name,
                        "media_type": media_type,
                        "size": st.st_size,
                        "mtime_ns": st.st_mtime_ns,
                        "sha256": digest,
                        "duplicate_of": duplicate_of,
                        "rights_status": default_rights,
                        "origin_root": str(base.resolve()),
                    }
                )
    return items


def cmd_discover_assets(args: argparse.Namespace) -> None:
    root = Path(args.dir).resolve()
    load(root, auto_normalize=False)
    scan_roots = [Path(r).resolve() for r in (args.root or [str(root)])]
    assets = discover_assets(scan_roots, max_files=args.max_files, default_rights=args.rights)
    index_path = contained(root, root / "analysis" / "assets-index.json")
    index_path.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "generated_at": now(),
        "roots": [str(r) for r in scan_roots],
        "count": len(assets),
        "assets": assets,
    }
    index_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    if args.json:
        print(json.dumps(payload, indent=2))
    else:
        print(f"indexed {len(assets)} local asset(s) into {index_path}")


def probe_tool(name: str, cmd: str, ver_args: list[str]) -> dict[str, str]:
    exe = shutil.which(cmd)
    if not exe:
        return {"tool": name, "status": "unsupported", "detail": "not on PATH"}
    try:
        out = subprocess.run([exe, *ver_args], capture_output=True, text=True, timeout=15)
        output = (out.stdout or out.stderr).strip()
        if out.returncode != 0:
            detail = output.splitlines()[0][:80] if output else "no version output"
            return {
                "tool": name,
                "status": "configured-unavailable",
                "detail": f"version command exited {out.returncode}: {detail}",
            }
        if not output:
            return {
                "tool": name,
                "status": "configured-unavailable",
                "detail": "version command returned no output",
            }
        version = output.splitlines()[0][:80]
    except Exception as exc:  # noqa: BLE001 - report, never crash the doctor
        return {"tool": name, "status": "configured-unavailable", "detail": str(exc)}
    return {"tool": name, "status": "available", "detail": f"{version} [{exe}]"}


def cmd_doctor(args: argparse.Namespace) -> None:
    rows = [probe_tool(n, c, a) for n, (c, a) in TOOLS.items()]
    core = {"kdenlive", "melt", "ffmpeg", "ffprobe"}
    missing = [r["tool"] for r in rows if r["tool"] in core and r["status"] != "available"]
    if args.json:
        print(json.dumps(rows, indent=2))
    else:
        for r in rows:
            print(f"{r['tool']:<14} {r['status']:<26} {r['detail']}")
    if missing:
        if not args.json:
            print(f"core tools missing: {', '.join(missing)}")
        raise SystemExit(1)
    if not args.json:
        print("core media tools available (MCP servers still need per-tool diagnose)")


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(required=True)

    i = sub.add_parser("init")
    i.add_argument("dir")
    i.add_argument("--name")
    i.add_argument("--schema", type=int, choices=(1, 2), default=SCHEMA)
    i.add_argument("--stage", choices=STAGES, default="brief")
    i.set_defaults(fn=cmd_init)

    m = sub.add_parser("migrate")
    m.add_argument("dir")
    m.set_defaults(fn=cmd_migrate)

    a = sub.add_parser("add-source")
    a.add_argument("dir")
    a.add_argument("media")
    a.add_argument("--rights", choices=RIGHTS_STATUSES)
    a.add_argument("--license")
    a.add_argument("--origin-repo")
    a.add_argument("--origin-url")
    a.add_argument("--probe", action="store_true")
    a.set_defaults(fn=cmd_add_source)

    log_parser = sub.add_parser("log-op")
    log_parser.add_argument("dir")
    log_parser.add_argument("--tool", required=True)
    log_parser.add_argument("--action", required=True)
    log_parser.add_argument("--stage", choices=STAGES)
    log_parser.add_argument("--status", default="succeeded")
    log_parser.add_argument("--artifact", action="append")
    log_parser.set_defaults(fn=cmd_log_op)

    st = sub.add_parser("stage")
    st.add_argument("dir")
    st.add_argument("stage", choices=STAGES)
    st.add_argument("--summary")
    st.add_argument("--hint")
    st.set_defaults(fn=cmd_stage)

    rs = sub.add_parser("resume")
    rs.add_argument("dir")
    rs.add_argument("--json", action="store_true")
    rs.set_defaults(fn=cmd_resume)

    s = sub.add_parser("status")
    s.add_argument("dir")
    s.set_defaults(fn=cmd_status)

    da = sub.add_parser("discover-assets")
    da.add_argument("dir")
    da.add_argument("--root", action="append")
    da.add_argument("--max-files", type=int, default=500)
    da.add_argument("--rights", choices=RIGHTS_STATUSES, default="unverified-hold")
    da.add_argument("--json", action="store_true")
    da.set_defaults(fn=cmd_discover_assets)

    pa = sub.add_parser("prepare-audio")
    pa.add_argument("dir")
    pa.add_argument("input_media")
    pa.add_argument("--output")
    pa.set_defaults(fn=cmd_prepare_audio)

    ws = sub.add_parser("write-subtitles")
    ws.add_argument("dir")
    ws.add_argument("--segments", required=True)
    ws.add_argument("--format", choices=("srt", "ass"), default="srt")
    ws.add_argument("--output")
    ws.add_argument("--language", default="en")
    ws.add_argument("--model", default="small")
    ws.set_defaults(fn=cmd_write_subtitles)

    d = sub.add_parser("doctor")
    d.add_argument("--json", action="store_true")
    d.set_defaults(fn=cmd_doctor)

    args = p.parse_args()
    args.fn(args)


if __name__ == "__main__":
    main()
