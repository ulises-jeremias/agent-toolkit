#!/usr/bin/env python3
"""Deterministic ffmpeg media helper and pre-export privacy/redaction scanner.

Zero external dependencies (Python 3 standard library only). No personal or
employer names are hardcoded; supply custom blocked terms via extra_patterns
or a JSON config file at runtime.

Usage:
  visual_factory.py scan --path PATH [--text TEXT] [--text-file PATH] [--metadata-json PATH] [--blocked-pattern PAT]... [--json]
  visual_factory.py encode --input PATH --output PATH --preset vertical_1080x1920|landscape_1920x1080|terminal_cast_mp4 [--dry-run] [--blocked-pattern PAT]... [--json]
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any

DEFAULT_SENSITIVE_PATTERNS: tuple[tuple[str, str], ...] = (
    ("audit-private-marker", r"\.audit-private"),
    ("private-client-marker", r"(?:^|[^a-z0-9])private[-_]?client(?:[^a-z0-9]|$)"),
    ("internal-workstation-marker", r"internal[-_]?workstation"),
    ("api-token-literal", r"api[-_]?token\s*[:=]\s*\S+|api-token"),
    ("private-key-header", r"BEGIN\s+(?:RSA\s+|EC\s+|OPENSSH\s+|DSA\s+|PGP\s+)?PRIVATE\s+KEY"),
    ("github-classic-token", r"\bgh[pousr]_[A-Za-z0-9_]{8,}\b"),
    ("github-fine-grained-token", r"\bgithub_pat_[A-Za-z0-9_]{10,}\b"),
    ("bearer-auth-header", r"Bearer\s+[A-Za-z0-9._~+/=-]{6,}|Bearer\s+"),
    ("slack-token", r"\bxox[baprs]-[A-Za-z0-9-]{8,}\b"),
    ("aws-access-key", r"\bAKIA[0-9A-Z]{16}\b"),
    ("generic-secret-assignment", r"(?i)(?:secret|password|passwd|access_token)\s*[:=]\s*['\"]?[^\s'\"]{6,}"),
)


@dataclass(frozen=True)
class VideoPreset:
    name: str
    width: int
    height: int
    fps: int
    crf: int
    video_codec: str = "libx264"
    audio_codec: str = "aac"
    audio_bitrate: str = "160k"
    pix_fmt: str = "yuv420p"
    scale_flags: str = "lanczos"
    pad_color: str = "0x0B0F17"


VIDEO_PRESETS: dict[str, VideoPreset] = {
    "vertical_1080x1920": VideoPreset(
        name="vertical_1080x1920",
        width=1080,
        height=1920,
        fps=30,
        crf=20,
    ),
    "landscape_1920x1080": VideoPreset(
        name="landscape_1920x1080",
        width=1920,
        height=1080,
        fps=30,
        crf=19,
    ),
    "terminal_cast_mp4": VideoPreset(
        name="terminal_cast_mp4",
        width=1920,
        height=1080,
        fps=30,
        crf=18,
        scale_flags="lanczos",
        pad_color="0x0D1117",
    ),
}


def _compile_patterns(
    extra_patterns: list[str] | tuple[str, ...] = (),
) -> list[tuple[str, re.Pattern[str]]]:
    compiled: list[tuple[str, re.Pattern[str]]] = [
        (label, re.compile(pattern, re.IGNORECASE))
        for label, pattern in DEFAULT_SENSITIVE_PATTERNS
    ]
    for idx, raw in enumerate(extra_patterns):
        pat = str(raw).strip()
        if not pat:
            continue
        if any(ch in pat for ch in r"\^$[](){}+?"):
            regex = re.compile(pat, re.IGNORECASE)
        else:
            regex = re.compile(re.escape(pat), re.IGNORECASE)
        compiled.append((f"custom-blocked-{idx}", regex))
    return compiled


def _redact_match(snippet: str) -> str:
    cleaned = snippet.strip()
    if len(cleaned) <= 6:
        return "***"
    return f"{cleaned[:3]}***{cleaned[-2:]}"


def scan_text_for_sensitive_data(
    text: str,
    *,
    source_label: str = "text",
    extra_patterns: list[str] | tuple[str, ...] = (),
) -> list[dict[str, Any]]:
    """Scan a string for sensitive or forbidden patterns and return redacted findings."""
    compiled = _compile_patterns(extra_patterns)
    findings: list[dict[str, Any]] = []
    for line_no, line in enumerate(text.splitlines(), start=1):
        for rule_name, regex in compiled:
            match = regex.search(line)
            if match:
                findings.append(
                    {
                        "source": source_label,
                        "line": line_no,
                        "rule": rule_name,
                        "redacted_match": _redact_match(match.group(0)),
                    }
                )
    return findings


def _flatten_metadata(obj: Any, prefix: str = "metadata") -> list[tuple[str, str]]:
    pairs: list[tuple[str, str]] = []
    if isinstance(obj, dict):
        for k, v in obj.items():
            pairs.extend(_flatten_metadata(v, f"{prefix}.{k}"))
    elif isinstance(obj, list):
        for idx, item in enumerate(obj):
            pairs.extend(_flatten_metadata(item, f"{prefix}[{idx}]"))
    elif obj is not None:
        pairs.append((prefix, str(obj)))
    return pairs


def scan_export_package(
    *,
    paths: list[str | Path] = (),
    metadata: dict[str, Any] | None = None,
    texts: dict[str, str] | None = None,
    extra_patterns: list[str] | tuple[str, ...] = (),
) -> dict[str, Any]:
    """Run fail-closed privacy and redaction scan across paths, metadata, and script/subtitle text."""
    findings: list[dict[str, Any]] = []

    for path_item in paths:
        path_str = str(path_item)
        findings.extend(
            scan_text_for_sensitive_data(
                path_str,
                source_label=f"filename:{Path(path_str).name}",
                extra_patterns=extra_patterns,
            )
        )

    if metadata:
        for meta_key, meta_val in _flatten_metadata(metadata):
            findings.extend(
                scan_text_for_sensitive_data(
                    f"{meta_key}={meta_val}",
                    source_label=meta_key,
                    extra_patterns=extra_patterns,
                )
            )

    if texts:
        for label, content in texts.items():
            findings.extend(
                scan_text_for_sensitive_data(
                    content,
                    source_label=label,
                    extra_patterns=extra_patterns,
                )
            )

    return {
        "safe_to_export": len(findings) == 0,
        "finding_count": len(findings),
        "findings": findings,
    }


def probe_media_metadata(media_path: str | Path, *, ffprobe_bin: str = "ffprobe") -> dict[str, Any]:
    """Read container and stream metadata via ffprobe if installed."""
    if shutil.which(ffprobe_bin) is None:
        return {"ffprobe_available": False, "tags": {}}
    proc = subprocess.run(
        [
            ffprobe_bin,
            "-v",
            "quiet",
            "-print_format",
            "json",
            "-show_format",
            "-show_streams",
            str(media_path),
        ],
        capture_output=True,
        text=True,
        timeout=30,
        check=False,
    )
    if proc.returncode != 0:
        return {"ffprobe_available": True, "error": proc.stderr.strip(), "tags": {}}
    try:
        return json.loads(proc.stdout or "{}")
    except json.JSONDecodeError:
        return {"ffprobe_available": True, "error": "invalid ffprobe json", "tags": {}}


def build_ffmpeg_encode_command(
    input_path: str | Path,
    output_path: str | Path,
    *,
    preset_name: str = "landscape_1920x1080",
    strip_metadata: bool = True,
    fps: int | None = None,
    ffmpeg_bin: str = "ffmpeg",
) -> list[str]:
    """Build a deterministic ffmpeg command for vertical, landscape, or terminal cast MP4."""
    if preset_name not in VIDEO_PRESETS:
        raise ValueError(
            f"Unknown preset {preset_name!r}; expected one of {sorted(VIDEO_PRESETS)}"
        )
    preset = VIDEO_PRESETS[preset_name]
    target_fps = fps or preset.fps
    vf = (
        f"scale={preset.width}:{preset.height}:force_original_aspect_ratio=decrease:"
        f"flags={preset.scale_flags},"
        f"pad={preset.width}:{preset.height}:(ow-iw)/2:(oh-ih)/2:color={preset.pad_color},"
        "setsar=1"
    )
    cmd = [
        ffmpeg_bin,
        "-y",
        "-i",
        str(input_path),
        "-vf",
        vf,
        "-r",
        str(target_fps),
        "-c:v",
        preset.video_codec,
        "-preset",
        "medium",
        "-crf",
        str(preset.crf),
        "-pix_fmt",
        preset.pix_fmt,
        "-movflags",
        "+faststart",
    ]
    if preset_name == "terminal_cast_mp4":
        cmd.append("-an")
    else:
        cmd.extend(["-c:a", preset.audio_codec, "-b:a", preset.audio_bitrate])
    if strip_metadata:
        cmd.extend(["-map_metadata", "-1"])
    cmd.append(str(output_path))
    return cmd


def encode_media(
    input_path: str | Path,
    output_path: str | Path,
    *,
    preset_name: str = "landscape_1920x1080",
    subtitle_or_script_text: str = "",
    metadata: dict[str, Any] | None = None,
    extra_blocked_patterns: list[str] | tuple[str, ...] = (),
    strip_metadata: bool = True,
    dry_run: bool = False,
    ffmpeg_bin: str = "ffmpeg",
) -> dict[str, Any]:
    """Run fail-closed privacy scan and execute (or dry-run) deterministic ffmpeg encoding."""
    scan_texts = {"script_or_subtitles": subtitle_or_script_text} if subtitle_or_script_text else {}
    scan = scan_export_package(
        paths=[input_path, output_path],
        metadata=metadata,
        texts=scan_texts,
        extra_patterns=extra_blocked_patterns,
    )
    if not scan["safe_to_export"]:
        return {
            "ok": False,
            "blocked_by_privacy_scan": True,
            "privacy_scan": scan,
            "command": None,
        }

    cmd = build_ffmpeg_encode_command(
        input_path,
        output_path,
        preset_name=preset_name,
        strip_metadata=strip_metadata,
        ffmpeg_bin=ffmpeg_bin,
    )
    if dry_run:
        return {
            "ok": True,
            "dry_run": True,
            "blocked_by_privacy_scan": False,
            "privacy_scan": scan,
            "command": cmd,
        }

    if shutil.which(ffmpeg_bin) is None:
        return {
            "ok": False,
            "blocked_by_privacy_scan": False,
            "error": f"{ffmpeg_bin} not found on PATH",
            "privacy_scan": scan,
            "command": cmd,
        }

    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=600, check=False)
    return {
        "ok": proc.returncode == 0,
        "returncode": proc.returncode,
        "blocked_by_privacy_scan": False,
        "privacy_scan": scan,
        "command": cmd,
        "stderr_tail": proc.stderr[-800:] if proc.stderr else "",
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Deterministic ffmpeg export helper and pre-export privacy scanner."
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_scan = sub.add_parser("scan", help="Scan filenames, metadata, and text for sensitive leaks")
    p_scan.add_argument("--path", action="append", default=[], help="Filename or path to scan")
    p_scan.add_argument("--text", default="", help="Inline subtitle or script text to scan")
    p_scan.add_argument("--text-file", help="Path to subtitle/script text file")
    p_scan.add_argument("--metadata-json", help="Path to metadata JSON file")
    p_scan.add_argument(
        "--blocked-pattern",
        action="append",
        default=[],
        help="Additional case-insensitive blocked pattern",
    )
    p_scan.add_argument("--json", action="store_true")

    p_enc = sub.add_parser("encode", help="Scan and encode media via ffmpeg preset")
    p_enc.add_argument("--input", required=True)
    p_enc.add_argument("--output", required=True)
    p_enc.add_argument("--preset", choices=sorted(VIDEO_PRESETS), default="landscape_1920x1080")
    p_enc.add_argument("--script-file", help="Optional subtitle or script file to privacy-scan")
    p_enc.add_argument("--blocked-pattern", action="append", default=[])
    p_enc.add_argument("--keep-metadata", action="store_true")
    p_enc.add_argument("--dry-run", action="store_true")
    p_enc.add_argument("--json", action="store_true")

    args = parser.parse_args(argv)

    if args.command == "scan":
        texts: dict[str, str] = {}
        if args.text:
            texts["inline_text"] = args.text
        if args.text_file:
            p = Path(args.text_file)
            texts[p.name] = p.read_text(encoding="utf-8")
        metadata = (
            json.loads(Path(args.metadata_json).read_text(encoding="utf-8"))
            if args.metadata_json
            else None
        )
        res = scan_export_package(
            paths=args.path,
            metadata=metadata,
            texts=texts,
            extra_patterns=args.blocked_pattern,
        )
        print(json.dumps(res, indent=2))
        return 0 if res["safe_to_export"] else 1

    if args.command == "encode":
        script_text = (
            Path(args.script_file).read_text(encoding="utf-8") if args.script_file else ""
        )
        res = encode_media(
            args.input,
            args.output,
            preset_name=args.preset,
            subtitle_or_script_text=script_text,
            extra_blocked_patterns=args.blocked_pattern,
            strip_metadata=not args.keep_metadata,
            dry_run=args.dry_run,
        )
        print(json.dumps(res, indent=2))
        return 0 if res["ok"] else 1

    return 2


if __name__ == "__main__":
    sys.exit(main())
