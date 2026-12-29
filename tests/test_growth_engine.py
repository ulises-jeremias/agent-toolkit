"""Unit tests for the reusable OSS growth intelligence, UTM analytics, and visual factory modules."""

from __future__ import annotations

import importlib.util
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).parent.parent
SCRIPTS_DIR = REPO_ROOT / "skills" / "social" / "social-studio" / "scripts"


def _load_module(name: str):
    path = SCRIPTS_DIR / f"{name}.py"
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def _run_cli(script_name: str, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(SCRIPTS_DIR / f"{script_name}.py"), *args],
        capture_output=True,
        text=True,
        timeout=30,
    )


def _sample_opportunity(**overrides) -> dict:
    base = {
        "id": "opp-001",
        "source_repo": "example-org/fast-runtime",
        "source_url": "https://github.com/example-org/fast-runtime/releases/tag/v1.2.0",
        "commit_sha": "abcdef1234567",
        "project": "fast-runtime",
        "technical_achievement": "Cut cold-start latency by 35% with static linker pass",
        "supporting_evidence": [
            "https://github.com/example-org/fast-runtime/blob/abcdef1234567/bench/startup.json"
        ],
        "audience": ["systems-engineers", "oss-maintainers"],
        "hook": "We removed dynamic symbol scanning and cold start dropped 35%.",
        "novelty": 8.5,
        "educational_value": 9.0,
        "visual_potential": 7.5,
        "reproducibility": 9.5,
        "timeliness": 8.0,
        "conversion_opportunity": 7.0,
        "claim_verification_status": "verified",
        "suggested_formats": ["x_post", "linkedin_story"],
        "suggested_platforms": ["x", "linkedin"],
        "required_assets": ["benchmark_chart_png"],
        "editorial_status": "DISCOVERED",
        "publication_history": [],
        "topics": ["compilers", "benchmarks"],
    }
    base.update(overrides)
    return base


# ---------------------------------------------------------------------------
# opportunity_scorer.py tests
# ---------------------------------------------------------------------------


def test_scoring_transparency_and_verification_multiplier() -> None:
    scorer = _load_module("opportunity_scorer")

    verified = scorer.score_opportunity(_sample_opportunity(claim_verification_status="verified"))
    unverified = scorer.score_opportunity(
        _sample_opportunity(id="opp-002", claim_verification_status="unverified")
    )
    rejected = scorer.score_opportunity(
        _sample_opportunity(id="opp-003", claim_verification_status="rejected")
    )

    bd = verified["score_breakdown"]
    assert pytest.approx(sum(bd["weights"].values()), abs=1e-5) == 1.0
    expected_raw = round(sum(info["weighted_points"] for info in bd["factors"].values()), 2)
    assert bd["raw_weighted_score"] == pytest.approx(expected_raw, abs=0.05)
    assert verified["score"] == pytest.approx(expected_raw, abs=0.05)
    assert unverified["score"] == pytest.approx(round(expected_raw * 0.35, 2), abs=0.05)
    assert rejected["score"] == 0.0


def test_fatigue_decay_penalizes_recently_promoted_project_and_topics() -> None:
    scorer = _load_module("opportunity_scorer")
    now = datetime(2026, 12, 29, 12, 0, tzinfo=timezone.utc)

    fresh = scorer.score_opportunity(
        _sample_opportunity(),
        recent_promotions=[],
        reference_time=now,
    )
    recent_same = scorer.score_opportunity(
        _sample_opportunity(),
        recent_promotions=[
            {
                "project": "fast-runtime",
                "topics": ["compilers", "benchmarks"],
                "published_at": "2026-12-28T12:00:00Z",
            },
            {
                "project": "fast-runtime",
                "topics": ["benchmarks"],
                "published_at": "2026-12-27T12:00:00Z",
            },
        ],
        reference_time=now,
    )
    old_same = scorer.score_opportunity(
        _sample_opportunity(),
        recent_promotions=[
            {
                "project": "fast-runtime",
                "topics": ["compilers"],
                "published_at": "2026-11-01T12:00:00Z",
            }
        ],
        reference_time=now,
    )

    assert recent_same["score"] < old_same["score"] < fresh["score"]
    assert 0.45 <= recent_same["score_breakdown"]["fatigue_decay"]["multiplier"] < 0.85
    assert recent_same["score_breakdown"]["fatigue_decay"]["matched_promotions"] == 2


def test_deduplication_by_url_commit_sha_and_normalized_title() -> None:
    scorer = _load_module("opportunity_scorer")
    items = [
        _sample_opportunity(id="base"),
        _sample_opportunity(
            id="dup-url",
            source_url="https://github.com/example-org/fast-runtime/releases/tag/v1.2.0/?utm_source=x#top",
            commit_sha="1111111",
            technical_achievement="Completely different phrasing",
        ),
        _sample_opportunity(
            id="dup-sha",
            source_url="https://github.com/example-org/fast-runtime/commit/abcdef1234567",
            commit_sha="abcdef1234567",
            technical_achievement="Another distinct headline",
        ),
        _sample_opportunity(
            id="dup-title",
            source_url="https://github.com/example-org/fast-runtime/pull/99",
            commit_sha="2222222",
            technical_achievement="cut cold start latency by 35 with static linker pass!",
        ),
        _sample_opportunity(
            id="unique-second",
            source_url="https://github.com/example-org/fast-runtime/pull/100",
            commit_sha="3333333",
            technical_achievement="Added ARM64 native CI build runner",
        ),
    ]

    res = scorer.deduplicate_opportunities(items)
    assert res["unique_count"] == 2
    assert [u["id"] for u in res["unique"]] == ["base", "unique-second"]
    reasons = {d["id"]: d["reason"] for d in res["duplicates"]}
    assert reasons["dup-url"] == "duplicate_source_url"
    assert reasons["dup-sha"] == "duplicate_commit_sha"
    assert reasons["dup-title"] == "duplicate_normalized_title"


def test_fail_closed_allowlist_and_blocked_patterns() -> None:
    scorer = _load_module("opportunity_scorer")
    allowlist = ["example-org/fast-runtime", "example-org/docs"]
    blocked = ["acme-internal", r"\.audit-private"]

    ok = scorer.check_source_policy(
        "example-org/fast-runtime",
        source_url="https://github.com/example-org/fast-runtime",
        allowlisted_repos=allowlist,
        blocked_patterns=blocked,
    )
    assert ok["allowed"] is True

    unlisted = scorer.check_source_policy(
        "random-org/unknown-repo",
        allowlisted_repos=allowlist,
        blocked_patterns=blocked,
    )
    assert unlisted["allowed"] is False
    assert "fail-closed" in unlisted["reason"]

    denied_custom = scorer.check_source_policy(
        "acme-internal/platform",
        allowlisted_repos=[*allowlist, "acme-internal/platform"],
        blocked_patterns=blocked,
    )
    assert denied_custom["allowed"] is False
    assert "hard-denied" in denied_custom["reason"]

    denied_audit = scorer.check_source_policy(
        "example-org/repo.audit-private",
        allowlisted_repos=["example-org/repo.audit-private"],
        blocked_patterns=blocked,
    )
    assert denied_audit["allowed"] is False


def test_editorial_lifecycle_state_validation() -> None:
    scorer = _load_module("opportunity_scorer")
    states = scorer.EDITORIAL_LIFECYCLE_STATES
    assert states[0] == "DISCOVERED"
    assert states[-1] == "LEARNED"
    assert len(states) == 12

    # Valid complete sequential walk with verified evidence
    for cur, nxt in zip(states, states[1:]):
        res = scorer.validate_lifecycle_transition(
            cur, nxt, claim_verification_status="verified", supporting_evidence_count=2
        )
        assert res["valid"] is True, res

    # Skip rejected by default
    skip = scorer.validate_lifecycle_transition(
        "DISCOVERED", "APPROVED", claim_verification_status="verified", supporting_evidence_count=1
    )
    assert skip["valid"] is False
    assert "skip" in skip["reason"]

    # Backward transition rejected
    back = scorer.validate_lifecycle_transition(
        "PUBLISHED", "DRAFTED", claim_verification_status="verified", supporting_evidence_count=1
    )
    assert back["valid"] is False
    assert "backward" in back["reason"]

    # Fact-check gate requires verified claims
    unverified_gate = scorer.validate_lifecycle_transition(
        "DRAFTED",
        "FACT_CHECKED",
        claim_verification_status="unverified",
        supporting_evidence_count=1,
    )
    assert unverified_gate["valid"] is False
    assert "verified" in unverified_gate["reason"]

    # Evidence gate requires at least one supporting evidence item
    no_ev = scorer.validate_lifecycle_transition(
        "DISCOVERED", "EVIDENCE_COLLECTED", supporting_evidence_count=0
    )
    assert no_ev["valid"] is False


# ---------------------------------------------------------------------------
# utm_analytics.py tests
# ---------------------------------------------------------------------------


def test_utm_builder_determinism_and_canonical_preservation() -> None:
    utm = _load_module("utm_analytics")

    first = utm.build_utm_url(
        "https://Example.DEV/try/?ref=docs&utm_source=stale#install",
        utm_source="X",
        utm_medium="Social Organic",
        utm_campaign="Q1_Launch",
        utm_content="Hook-A",
    )
    second = utm.build_utm_url(
        first["tagged_url"],
        utm_source="x",
        utm_medium="social-organic",
        utm_campaign="q1_launch",
        utm_content="hook-a",
    )

    assert first["canonical_url"] == "https://example.dev/try/?ref=docs#install"
    assert first["tagged_url"] == second["tagged_url"]
    assert (
        first["tagged_url"]
        == "https://example.dev/try/?ref=docs&utm_source=x&utm_medium=social-organic"
        "&utm_campaign=q1_launch&utm_content=hook-a#install"
    )
    assert utm.strip_utm_url(first["tagged_url"]) == first["canonical_url"]


def test_github_snapshot_preserves_null_for_unavailable_metrics_and_blocks_private() -> None:
    utm = _load_module("utm_analytics")

    def fake_fetcher(endpoint: str):
        if endpoint == "repos/example-org/public-tool":
            return (
                True,
                {
                    "stargazers_count": 42,
                    "forks_count": 5,
                    "open_issues_count": 3,
                    "subscribers_count": 4,
                    "pushed_at": "2026-12-28T00:00:00Z",
                    "html_url": "https://github.com/example-org/public-tool",
                    "private": False,
                },
                "",
            )
        if endpoint == "repos/example-org/public-tool/releases/latest":
            return False, None, "HTTP 404: Not Found"
        if endpoint == "repos/example-org/public-tool/traffic/views":
            return False, None, "HTTP 403: Must have push access"
        if endpoint == "repos/example-org/public-tool/traffic/clones":
            return True, {"count": 120, "uniques": 34}, ""
        raise AssertionError(f"Unexpected endpoint called: {endpoint}")

    snap = utm.collect_github_snapshot(
        ["example-org/public-tool", "client/secret-repo", "unlisted/repo"],
        allowlisted_repos=["example-org/public-tool"],
        api_fetcher=fake_fetcher,
        captured_at_utc="2026-12-29T12:00:00Z",
    )

    assert snap["repo_count"] == 1
    assert snap["rejected_count"] == 2
    repo_entry = snap["repositories"][0]
    assert repo_entry["stars"] == 42
    assert repo_entry["views_14d"] is None
    assert repo_entry["metrics"]["views_14d"]["availability"] == "unavailable"
    assert repo_entry["latest_release"] is None
    assert repo_entry["metrics"]["latest_release"]["availability"] == "unavailable"
    assert repo_entry["clones_14d"] == {"count": 120, "uniques": 34}
    assert repo_entry["metrics"]["clones_14d"]["availability"] == "available"


def test_experiment_evaluator_sample_size_guard_and_bookmark_ratio() -> None:
    utm = _load_module("utm_analytics")

    small_a = [
        {"engagement_rate": 0.02, "likes": 10, "bookmarks": 5, "impressions": 500},
        {"engagement_rate": 0.03, "likes": 20, "bookmarks": 8, "impressions": 700},
    ]
    small_b = [
        {"engagement_rate": 0.09, "likes": 40, "bookmarks": 24, "impressions": 1200},
        {"engagement_rate": 0.11, "likes": 50, "bookmarks": 30, "impressions": 1500},
    ]

    inconclusive = utm.evaluate_experiment(
        "exp-hook-style",
        "Technical diagram hooks improve bookmark rate over text-only hooks.",
        small_a,
        small_b,
        min_sample_size=10,
    )
    assert inconclusive["sufficient_sample_size"] is False
    assert inconclusive["statistically_significant"] is False
    assert inconclusive["decision"] == "inconclusive"
    assert inconclusive["variant_b"]["bookmark_to_like_ratio_aggregate"]["value"] == pytest.approx(
        54 / 90, abs=1e-4
    )

    large_a = [
        {"engagement_rate": 0.02 + i * 0.001, "likes": 10, "bookmarks": 2} for i in range(12)
    ]
    large_b = [
        {"engagement_rate": 0.05 + i * 0.001, "likes": 20, "bookmarks": 12} for i in range(12)
    ]
    directional = utm.evaluate_experiment(
        "exp-hook-style",
        "Technical diagram hooks improve engagement rate.",
        large_a,
        large_b,
        min_sample_size=10,
    )
    assert directional["sufficient_sample_size"] is True
    assert directional["decision"] == "directional_lead_variant_b"
    assert directional["statistically_significant"] is False
    assert directional["median_delta_b_minus_a"] > 0


# ---------------------------------------------------------------------------
# visual_factory.py tests
# ---------------------------------------------------------------------------


def test_visual_redaction_scanner_blocks_secrets_and_custom_patterns() -> None:
    vf = _load_module("visual_factory")

    clean = vf.scan_export_package(
        paths=["exports/demo-terminal-1080p.mp4"],
        metadata={"title": "Public OSS Demo", "encoder": "Lavf60"},
        texts={"captions.srt": "1\n00:00:00,000 --> 00:00:03,000\nClean compile in 0.4s."},
        extra_patterns=["acme-corp", "project-secret-codename"],
    )
    assert clean["safe_to_export"] is True
    assert clean["finding_count"] == 0

    leaky = vf.scan_export_package(
        paths=["exports/acme-corp/.audit-private/demo.mp4"],
        metadata={"comment": "Authorization: Bearer abcdef123456"},
        texts={
            "script.txt": (
                "api-token=supersecret123\n"
                "-----BEGIN PRIVATE KEY-----\n"
                "ghp_1234567890abcdef1234567890\n"
                "Mentions project-secret-codename in passing"
            )
        },
        extra_patterns=["acme-corp", "project-secret-codename"],
    )
    assert leaky["safe_to_export"] is False
    rules = {f["rule"] for f in leaky["findings"]}
    assert "audit-private-marker" in rules
    assert "bearer-auth-header" in rules
    assert "api-token-literal" in rules
    assert "private-key-header" in rules
    assert "github-classic-token" in rules
    assert "custom-blocked-0" in rules
    assert "custom-blocked-1" in rules


def test_ffmpeg_command_builder_and_fail_closed_encode_guard(tmp_path: Path) -> None:
    vf = _load_module("visual_factory")

    cmd_vert = vf.build_ffmpeg_encode_command(
        "raw.mov", "out_vertical.mp4", preset_name="vertical_1080x1920"
    )
    assert "1080:1920" in " ".join(cmd_vert)
    assert "-map_metadata" in cmd_vert

    cmd_land = vf.build_ffmpeg_encode_command(
        "raw.mov", "out_landscape.mp4", preset_name="landscape_1920x1080"
    )
    assert "1920:1080" in " ".join(cmd_land)

    cmd_term = vf.build_ffmpeg_encode_command(
        "cast.webm", "cast.mp4", preset_name="terminal_cast_mp4"
    )
    assert "-an" in cmd_term

    blocked = vf.encode_media(
        "raw.mov",
        "out.mp4",
        preset_name="vertical_1080x1920",
        subtitle_or_script_text="export TOKEN=ghp_1234567890abcdef",
        dry_run=True,
    )
    assert blocked["ok"] is False
    assert blocked["blocked_by_privacy_scan"] is True
    assert blocked["command"] is None

    dry_ok = vf.encode_media(
        "raw.mov",
        "out.mp4",
        preset_name="vertical_1080x1920",
        subtitle_or_script_text="Public terminal walkthrough",
        dry_run=True,
    )
    assert dry_ok["ok"] is True
    assert dry_ok["dry_run"] is True
    assert isinstance(dry_ok["command"], list)

    # CLI smoke test
    cli_scan = _run_cli(
        "visual_factory",
        "scan",
        "--path",
        "exports/private.audit-private.mp4",
        "--json",
    )
    assert cli_scan.returncode == 1
    assert json.loads(cli_scan.stdout)["safe_to_export"] is False

    opp_file = tmp_path / "opps.json"
    opp_file.write_text(json.dumps([_sample_opportunity()]), encoding="utf-8")
    cli_score = _run_cli("opportunity_scorer", "score", "--input", str(opp_file), "--json")
    assert cli_score.returncode == 0
    assert json.loads(cli_score.stdout)["ranked_count"] == 1

    cli_utm = _run_cli(
        "utm_analytics",
        "build-utm",
        "--url",
        "https://example.dev/docs",
        "--source",
        "x",
        "--medium",
        "social",
        "--campaign",
        "launch",
        "--json",
    )
    assert cli_utm.returncode == 0
    assert "utm_campaign=launch" in json.loads(cli_utm.stdout)["tagged_url"]
