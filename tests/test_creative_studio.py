"""Creative Studio: project helper, registry, product and MCP contracts.

Unit tests always run. The integration tests at the bottom exercise real
ffmpeg/ffprobe behaviour and are skipped when the tools are absent; the
Kdenlive MCP end-to-end flow is documented (with host evidence) in
docs/creative-studio/COMPATIBILITY.md and is not faked here.
"""

from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

yaml = pytest.importorskip("yaml")
jsonschema = pytest.importorskip("jsonschema")

REPO_ROOT = Path(__file__).parent.parent
HELPER_PATH = (
    REPO_ROOT / "skills" / "creative" / "creative-studio" / "scripts" / "creative_project.py"
)
REGISTRY_PATH = REPO_ROOT / "capabilities" / "skills" / "registry.yaml"
PRODUCTS_PATH = REPO_ROOT / "distributions" / "products.yaml"
MCP_DIR = REPO_ROOT / "mcp" / "registry"
MCP_TEMPLATES_DIR = REPO_ROOT / "mcp" / "templates"
MCP_SCHEMA_PATH = REPO_ROOT / "schemas" / "mcp-provider.schema.yaml"
MCP_V_PATH = REPO_ROOT / "modules" / "agent_toolkit_core" / "mcp.v"

CREATIVE_MCP_APPS = ("kdenlive", "blender", "gimp", "inkscape", "krita", "obs", "reaper")

CREATIVE_SKILLS = [
    "creative/audio-production",
    "creative/content-production",
    "creative/creative-studio",
    "creative/image-editing",
    "creative/media-qa",
    "creative/motion-graphics",
    "creative/video-analysis",
    "creative/video-editing",
]
CREATIVE_AGENTS = [
    "audio-engineer",
    "creative-director",
    "media-qa-reviewer",
    "motion-designer",
    "video-editor",
    "visual-designer",
]


def _helper():
    spec = importlib.util.spec_from_file_location("creative_project", HELPER_PATH)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _run_helper(*args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(HELPER_PATH), *args],
        capture_output=True,
        text=True,
        timeout=60,
    )


def test_helper_init_status_and_source_preservation(tmp_path: Path) -> None:
    proj = tmp_path / "proj"
    media = tmp_path / "clip.bin"
    media.write_bytes(b"x" * (2 << 20))

    assert _run_helper("init", str(proj), "--name", "unit").returncode == 0
    data = json.loads((proj / "project.json").read_text())
    assert data["name"] == "unit"
    for d in ("sources", "analysis", "edit", "assets", "preview", "export", "qa"):
        assert (proj / d).is_dir()

    assert _run_helper("add-source", str(proj), str(media)).returncode == 0
    assert _run_helper("status", str(proj)).returncode == 0

    # Full-file hash verification catches a same-size tail edit with restored mtime.
    added_stat = media.stat()
    media.write_bytes(b"x" * ((2 << 20) - 1) + b"y")
    os.utime(media, ns=(added_stat.st_atime_ns, added_stat.st_mtime_ns))
    result = _run_helper("status", str(proj))
    assert result.returncode != 0
    assert "source content changed since add" in result.stdout


def test_doctor_rejects_core_tool_that_exits_nonzero(tmp_path: Path, monkeypatch) -> None:
    helper = _helper()
    broken_tool = tmp_path / "ffmpeg"
    broken_tool.write_text("#!/bin/sh\necho 'ffmpeg 9.0'\nexit 1\n")
    broken_tool.chmod(0o755)
    monkeypatch.setattr(helper.shutil, "which", lambda _command: str(broken_tool))

    result = helper.probe_tool("ffmpeg", "ffmpeg", ["-version"])

    assert result["status"] == "configured-unavailable"
    assert "exited 1" in result["detail"]


def test_status_labels_legacy_partial_digest_as_sampled(tmp_path: Path) -> None:
    proj = tmp_path / "proj"
    media = tmp_path / "clip.bin"
    media.write_bytes(b"x" * 2048)
    assert _run_helper("init", str(proj)).returncode == 0
    assert _run_helper("add-source", str(proj), str(media)).returncode == 0

    manifest = json.loads((proj / "project.json").read_text())
    source = manifest["sources"][0]
    source["sha256_head_1mb"] = source.pop("sha256")
    (proj / "project.json").write_text(json.dumps(manifest))

    result = _run_helper("status", str(proj))

    assert result.returncode == 0
    assert "first-MiB digest" in result.stdout
    assert "need stronger verification" in result.stdout


def test_status_warns_when_legacy_source_has_no_digest(tmp_path: Path) -> None:
    proj = tmp_path / "proj"
    media = tmp_path / "clip.bin"
    media.write_bytes(b"x" * 2048)
    assert _run_helper("init", str(proj)).returncode == 0
    assert _run_helper("add-source", str(proj), str(media)).returncode == 0

    manifest = json.loads((proj / "project.json").read_text())
    manifest["sources"][0].pop("sha256")
    (proj / "project.json").write_text(json.dumps(manifest))

    result = _run_helper("status", str(proj))

    assert result.returncode == 0
    assert "source has no content digest" in result.stdout


def test_helper_rejects_path_traversal(tmp_path: Path) -> None:
    proj = tmp_path / "proj"
    assert _run_helper("init", str(proj)).returncode == 0
    result = _run_helper(
        "log-op",
        str(proj),
        "--tool",
        "x",
        "--action",
        "bad",
        "--artifact",
        "/etc/passwd",
    )
    assert result.returncode != 0
    assert "escapes" in (result.stdout + result.stderr)


def test_helper_doctor_reports_core_tools(tmp_path: Path) -> None:
    empty_path = tmp_path / "empty-path"
    empty_path.mkdir(exist_ok=True)
    result = subprocess.run(
        [sys.executable, str(HELPER_PATH), "doctor", "--json"],
        capture_output=True,
        text=True,
        timeout=60,
        env={**os.environ, "PATH": str(empty_path)},
    )
    rows = {r["tool"]: r["status"] for r in json.loads(result.stdout)}
    for core in ("kdenlive", "melt", "ffmpeg", "ffprobe"):
        assert rows[core] == "unsupported"
    assert result.returncode == 1


def test_registry_owns_creative_skills() -> None:
    data = yaml.safe_load(REGISTRY_PATH.read_text())
    by_id = {s["id"]: s for s in data["skills"]}
    assert data["count"] == len(data["skills"])
    for skill_id in CREATIVE_SKILLS:
        assert skill_id in by_id, skill_id
        assert by_id[skill_id]["holistic_owner"] == "designer"
        assert by_id[skill_id]["origin"] == "first-party"
    # Every cross-reference must resolve.
    for skill_id in CREATIVE_SKILLS:
        entry = by_id[skill_id]
        for key in ("overlap", "complementary", "prerequisites", "follow_ups"):
            for ref in entry[key] or []:
                assert ref in by_id, f"{skill_id} -> {ref}"


def test_creative_product_is_opt_in() -> None:
    data = yaml.safe_load(PRODUCTS_PATH.read_text())
    products = {p["id"]: p for p in data["products"]}
    studio = products["agent-toolkit-creative-studio"]
    assert studio["security"]["default_enabled"] is False
    assert studio["security"]["approval_required"] is True
    for skill_id in CREATIVE_SKILLS:
        assert skill_id in studio["includes"]["skills"]
    for agent in CREATIVE_AGENTS:
        assert agent in studio["includes"]["agents"]
    # Complete catalog covers the creative surface too.
    complete = products["agent-toolkit-complete"]["includes"]
    for skill_id in CREATIVE_SKILLS:
        assert skill_id in complete["skills"]


def test_mcp_entries_have_pinned_provenance_and_safety() -> None:
    for mcp_id in ("kdenlive", "blender", "gimp", "krita", "inkscape", "obs", "reaper", "comfyui"):
        data = yaml.safe_load((MCP_DIR / f"{mcp_id}.yaml").read_text())
        assert data["id"] == mcp_id
        policy = data["implementation"]["version_policy"]
        assert "pin" in policy, mcp_id
        assert data["security"]["notes"], mcp_id
    blender = yaml.safe_load((MCP_DIR / "blender.yaml").read_text())
    assert blender["approval"]["default"] == "explicit"
    obs = yaml.safe_load((MCP_DIR / "obs.yaml").read_text())
    assert obs["approval"]["default"] == "explicit"
    assert obs["security"]["network_hosts"] == ["127.0.0.1"]


def test_creative_mcp_registry_entries_validate_against_schema() -> None:
    schema = yaml.safe_load(MCP_SCHEMA_PATH.read_text(encoding="utf-8"))
    for mcp_id in (*CREATIVE_MCP_APPS, "comfyui"):
        data = yaml.safe_load((MCP_DIR / f"{mcp_id}.yaml").read_text(encoding="utf-8"))
        jsonschema.validate(instance=data, schema=schema)


def test_creative_mcp_templates_complete_valid_and_pinned() -> None:
    mcp_v_text = MCP_V_PATH.read_text(encoding="utf-8")
    pinned_shas = dict(re.findall(r"'([a-z0-9-]+)':\s*'([0-9a-f]{64})'", mcp_v_text))

    for mcp_id in CREATIVE_MCP_APPS:
        tdir = MCP_TEMPLATES_DIR / mcp_id
        cfg_path = tdir / "config.template.json"
        readme_path = tdir / "README.md"
        assert cfg_path.is_file(), f"missing {cfg_path}"
        assert readme_path.is_file(), f"missing {readme_path}"

        cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
        assert cfg["name"] == mcp_id
        cmd = cfg["command"]
        assert isinstance(cmd, str) and cmd
        assert " " not in cmd and "\t" not in cmd and ".." not in cmd
        assert "/" not in cmd or cmd.startswith("./")
        assert isinstance(cfg["args"], list) and all(isinstance(a, str) for a in cfg["args"])
        assert isinstance(cfg["env"], dict)
        assert "PLUGIN_ROOT" not in cfg["env"] and "PLUGIN_DATA" not in cfg["env"]

        reg = yaml.safe_load((MCP_DIR / f"{mcp_id}.yaml").read_text(encoding="utf-8"))
        for env_name in reg["auth"].get("env") or []:
            val = cfg["env"].get(env_name, "")
            assert re.fullmatch(r"\$\{[A-Z][A-Z0-9_]*\}", val), (mcp_id, env_name, val)

        sha = hashlib.sha256(cfg_path.read_bytes()).hexdigest()
        assert pinned_shas.get(mcp_id) == sha, f"mcp_pinned_shas mismatch for {mcp_id}"

        readme = readme_path.read_text(encoding="utf-8")
        policy_shas = re.findall(r"\b[0-9a-f]{40}\b", reg["implementation"]["version_policy"])
        assert policy_shas and policy_shas[0] in readme, f"{mcp_id} README missing pinned SHA"
        assert "## Uninstall" in readme, f"{mcp_id} README missing Uninstall section"


def test_creative_docs_document_all_templates_without_overclaiming() -> None:
    readme = (REPO_ROOT / "docs" / "creative-studio" / "README.md").read_text(encoding="utf-8")
    compat = (REPO_ROOT / "docs" / "creative-studio" / "COMPATIBILITY.md").read_text(
        encoding="utf-8"
    )
    for mcp_id in CREATIVE_MCP_APPS:
        assert f"mcp/templates/{mcp_id}/" in compat, mcp_id
        assert mcp_id in readme, mcp_id

    for line in compat.splitlines():
        for experimental_app in (
            "Blender Lab MCP",
            "GIMP MCP",
            "KritaPilot",
            "OBS MCP",
            "REAPER MCP",
        ):
            if line.startswith(f"| {experimental_app}"):
                assert "experimental" in line and "ready-verified" not in line, line


def test_skill_files_exist_for_every_registered_creative_skill() -> None:
    for skill_id in CREATIVE_SKILLS:
        domain, name = skill_id.split("/")
        assert (REPO_ROOT / "skills" / domain / name / "SKILL.md").is_file(), skill_id
    for agent in CREATIVE_AGENTS:
        assert (REPO_ROOT / "agents" / agent / "AGENT.md").is_file(), agent


@pytest.mark.skipif(
    shutil.which("ffmpeg") is None or shutil.which("ffprobe") is None,
    reason="ffmpeg/ffprobe not installed",
)
def test_audio_loudnorm_roundtrip_preserves_source(tmp_path: Path) -> None:
    """Acceptance scenario 3 (audio): measure, process, verify, keep source."""
    src = tmp_path / "tone.wav"
    out = tmp_path / "tone_norm.wav"
    subprocess.run(
        [
            "ffmpeg",
            "-hide_banner",
            "-loglevel",
            "error",
            "-y",
            "-f",
            "lavfi",
            "-i",
            "sine=frequency=1000:duration=2",
            "-c:a",
            "pcm_s16le",
            str(src),
        ],
        check=True,
        timeout=60,
    )
    before = src.read_bytes()

    def lufs(path: Path) -> float:
        proc = subprocess.run(
            [
                "ffmpeg",
                "-hide_banner",
                "-i",
                str(path),
                "-af",
                "loudnorm=I=-16:TP=-1.5:LRA=11:print_format=json",
                "-f",
                "null",
                "-",
            ],
            capture_output=True,
            text=True,
            timeout=60,
        )
        start, end = proc.stderr.rindex("{"), proc.stderr.rindex("}") + 1
        return float(json.loads(proc.stderr[start:end])["input_i"])

    input_i = lufs(src)
    assert not out.exists()
    subprocess.run(
        [
            "ffmpeg",
            "-hide_banner",
            "-loglevel",
            "error",
            "-y",
            "-i",
            str(src),
            "-af",
            "loudnorm=I=-16:TP=-1.5:LRA=11",
            "-c:a",
            "pcm_s16le",
            str(out),
        ],
        check=True,
        timeout=60,
    )
    output_i = lufs(out)
    assert abs(output_i - (-16.0)) < 1.0, (input_i, output_i)
    assert src.read_bytes() == before


def test_v2_lifecycle_migration_subtitles_and_asset_discovery(tmp_path: Path) -> None:
    proj = tmp_path / "v2-proj"
    assert _run_helper("init", str(proj), "--name", "v2-demo").returncode == 0
    manifest = json.loads((proj / "project.json").read_text(encoding="utf-8"))
    schema = json.loads((REPO_ROOT / "schemas" / "creative-project.schema.json").read_text())
    jsonschema.validate(manifest, schema)
    assert manifest["schema"] == 2
    assert manifest["stage"] == "brief"

    assert (
        _run_helper("stage", str(proj), "edit", "--summary", "Started Kdenlive edit").returncode
        == 0
    )
    resumed = _run_helper("resume", str(proj), "--json")
    assert resumed.returncode == 0
    assert json.loads(resumed.stdout)["stage"] == "edit"

    # Legacy schema: 1 -> schema: 2 auto-migration preserves sources & operations
    v1_proj = tmp_path / "v1-proj"
    assert _run_helper("init", str(v1_proj), "--name", "legacy", "--schema", "1").returncode == 0
    media = tmp_path / "clip.mp4"
    media.write_bytes(b"fake-media-bytes")
    assert (
        _run_helper(
            "add-source", str(v1_proj), str(media), "--rights", "authorized-capture"
        ).returncode
        == 0
    )
    assert _run_helper("migrate", str(v1_proj)).returncode == 0
    migrated = json.loads((v1_proj / "project.json").read_text(encoding="utf-8"))
    jsonschema.validate(migrated, schema)
    assert migrated["schema"] == 2
    assert len(migrated["sources"]) == 1
    assert migrated["sources"][0]["rights_status"] == "authorized-capture"

    # Subtitle output (.srt and .ass) from real segments only
    seg_file = tmp_path / "segments.json"
    seg_file.write_text(
        json.dumps([{"start": 0.5, "end": 2.25, "text": "HorneroOS boots cleanly."}]),
        encoding="utf-8",
    )
    assert (
        _run_helper(
            "write-subtitles", str(proj), "--segments", str(seg_file), "--format", "srt"
        ).returncode
        == 0
    )
    assert (
        _run_helper(
            "write-subtitles", str(proj), "--segments", str(seg_file), "--format", "ass"
        ).returncode
        == 0
    )
    assert "00:00:00,500 --> 00:00:02,250" in (proj / "analysis" / "subtitles.srt").read_text()
    assert "Dialogue: 0,0:00:00.50,0:00:02.25" in (proj / "analysis" / "subtitles.ass").read_text()

    # Local asset discovery with symlink refusal and SHA-256 deduplication
    scan_root = tmp_path / "scan"
    scan_root.mkdir()
    (scan_root / "hero.png").write_bytes(b"png-bytes")
    (scan_root / "hero-copy.png").write_bytes(b"png-bytes")
    (scan_root / "sprite.px.js").write_text("sprite('s', 'x')\n", encoding="utf-8")
    outside = tmp_path / "secret.png"
    outside.write_bytes(b"secret")
    (scan_root / "escape.png").symlink_to(outside)

    disc = _run_helper(
        "discover-assets",
        str(proj),
        "--root",
        str(scan_root),
        "--rights",
        "first-party-oss",
        "--json",
    )
    assert disc.returncode == 0
    payload = json.loads(disc.stdout)
    filenames = {a["filename"] for a in payload["assets"]}
    assert filenames == {"hero.png", "hero-copy.png", "sprite.px.js"}
    assert "escape.png" not in filenames
    dupes = [a for a in payload["assets"] if a["duplicate_of"] is not None]
    assert len(dupes) == 1


@pytest.mark.skipif(
    shutil.which("ffmpeg") is None or shutil.which("ffprobe") is None,
    reason="ffmpeg/ffprobe not installed",
)
def test_prepare_audio_16k_mono_wav_for_faster_whisper(tmp_path: Path) -> None:
    proj = tmp_path / "audio-proj"
    assert _run_helper("init", str(proj)).returncode == 0
    src = tmp_path / "stereo_44k.wav"
    subprocess.run(
        [
            "ffmpeg",
            "-hide_banner",
            "-loglevel",
            "error",
            "-y",
            "-f",
            "lavfi",
            "-i",
            "sine=frequency=440:sample_rate=44100:duration=1",
            "-ac",
            "2",
            "-c:a",
            "pcm_s16le",
            str(src),
        ],
        check=True,
        timeout=60,
    )
    res = _run_helper("prepare-audio", str(proj), str(src))
    assert res.returncode == 0
    wav_out = proj / "analysis" / "stereo_44k_16k_mono.wav"
    assert wav_out.is_file()
    probe = subprocess.run(
        [
            "ffprobe",
            "-v",
            "error",
            "-print_format",
            "json",
            "-show_streams",
            str(wav_out),
        ],
        capture_output=True,
        text=True,
        check=True,
        timeout=30,
    )
    stream = json.loads(probe.stdout)["streams"][0]
    assert int(stream["sample_rate"]) == 16000
    assert int(stream["channels"]) == 1
    assert stream["codec_name"] == "pcm_s16le"


def test_veasel_rel_path_sources_interop_and_containment(tmp_path: Path) -> None:
    proj = tmp_path / "veasel-interop"
    (proj / "sources").mkdir(parents=True)
    clip = proj / "sources" / "clip.mp4"
    clip.write_bytes(b"veasel-creative-source-bytes")
    st = clip.stat()
    digest = hashlib.sha256(clip.read_bytes()).hexdigest()

    manifest = {
        "schema": 2,
        "id": "veasel-interop",
        "title": "Veasel Interop Project",
        "stage": "capture",
        "created_at": "2026-12-16T01:00:00Z",
        "updated_at": "2026-12-16T01:00:00Z",
        "sources": [
            {
                "id": "src-1",
                "rel_path": "sources/clip.mp4",
                "sha256": digest,
                "size": st.st_size,
                "mtime_ns": st.st_mtime_ns,
                "mime": "video/mp4",
                "rights_status": "authorized-capture",
                "immutable": True,
            }
        ],
        "operations": [],
        "artifacts": [],
        "checkpoints": [
            {
                "at": "2026-12-16T01:00:00Z",
                "stage": "capture",
                "summary": "Captured by Veasel creative.v",
            }
        ],
    }
    (proj / "project.json").write_text(json.dumps(manifest), encoding="utf-8")

    st_res = _run_helper("status", str(proj))
    assert st_res.returncode == 0, st_res.stdout + st_res.stderr
    assert "source content verified: OK" in st_res.stdout

    res_out = _run_helper("resume", str(proj), "--json")
    assert res_out.returncode == 0, res_out.stdout + res_out.stderr
    assert json.loads(res_out.stdout)["sources_count"] == 1

    # Escaping rel_path must fail closed
    manifest["sources"][0]["rel_path"] = "../../etc/passwd"
    (proj / "project.json").write_text(json.dumps(manifest), encoding="utf-8")
    bad_res = _run_helper("status", str(proj))
    assert bad_res.returncode != 0
    assert "escapes project root" in bad_res.stdout
