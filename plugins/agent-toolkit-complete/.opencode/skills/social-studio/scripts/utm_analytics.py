#!/usr/bin/env python3
"""Deterministic UTM link builder, GitHub ecosystem snapshot collector, and experiment evaluator.

Zero external dependencies (Python 3 standard library only). Missing or inaccessible
metrics are always emitted as null with availability='unavailable', never zero.

Usage:
  utm_analytics.py build-utm --url URL --source SRC --medium MED --campaign CAMP [--content CNT] [--term TERM] [--json]
  utm_analytics.py snapshot-github --repos REPO[,REPO...] [--allowlist PATH] [--no-traffic] [--output PATH] [--json]
  utm_analytics.py evaluate-experiment --input PATH [--min-sample-size N] [--json]
"""

from __future__ import annotations

import argparse
import json
import re
import statistics
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

UTM_PARAM_ORDER: tuple[str, ...] = (
    "utm_source",
    "utm_medium",
    "utm_campaign",
    "utm_content",
    "utm_term",
)

DEFAULT_BLOCKED_PATTERNS: tuple[str, ...] = (
    r"(^|/)private(/|-|_|$)",
    r"(^|/)client(/|-|_|$)",
    r"\.audit-private",
    r"private-client",
    r"internal-workstation",
)

REPO_SLUG_RE = re.compile(r"^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$")
UTM_SAFE_RE = re.compile(r"[^a-z0-9._-]+")


def _iso_now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def _normalize_utm_token(value: str, field_name: str) -> str:
    cleaned = UTM_SAFE_RE.sub("-", value.strip().lower()).strip("-")
    if not cleaned:
        raise ValueError(f"{field_name} must contain at least one alphanumeric character")
    return cleaned


def strip_utm_url(url: str) -> str:
    """Return the clean canonical URL with all utm_* query parameters removed."""
    parts = urlsplit(url.strip())
    if parts.scheme.lower() not in ("http", "https") or not parts.netloc:
        raise ValueError(f"Invalid http(s) URL: {url!r}")
    kept = [
        (k, v)
        for k, v in parse_qsl(parts.query, keep_blank_values=True)
        if not k.lower().startswith("utm_")
    ]
    return urlunsplit(
        (
            parts.scheme.lower(),
            parts.netloc.lower(),
            parts.path,
            urlencode(kept, doseq=True),
            parts.fragment,
        )
    )


def build_utm_url(
    base_url: str,
    *,
    utm_source: str,
    utm_medium: str,
    utm_campaign: str,
    utm_content: str | None = None,
    utm_term: str | None = None,
) -> dict[str, str]:
    """Deterministically attach canonical UTM parameters while preserving clean base URLs."""
    canonical_url = strip_utm_url(base_url)
    parts = urlsplit(canonical_url)

    non_utm_params = [
        (k, v)
        for k, v in parse_qsl(parts.query, keep_blank_values=True)
        if not k.lower().startswith("utm_")
    ]
    utm_values: list[tuple[str, str]] = [
        ("utm_source", _normalize_utm_token(utm_source, "utm_source")),
        ("utm_medium", _normalize_utm_token(utm_medium, "utm_medium")),
        ("utm_campaign", _normalize_utm_token(utm_campaign, "utm_campaign")),
    ]
    if utm_content is not None and utm_content.strip():
        utm_values.append(("utm_content", _normalize_utm_token(utm_content, "utm_content")))
    if utm_term is not None and utm_term.strip():
        utm_values.append(("utm_term", _normalize_utm_token(utm_term, "utm_term")))

    final_query = urlencode([*non_utm_params, *utm_values], doseq=True)
    tagged_url = urlunsplit(
        (parts.scheme, parts.netloc, parts.path, final_query, parts.fragment)
    )
    return {
        "canonical_url": canonical_url,
        "tagged_url": tagged_url,
        **dict(utm_values),
    }


def _metric_available(value: Any) -> dict[str, Any]:
    return {"value": value, "availability": "available"}


def _metric_unavailable(reason: str) -> dict[str, Any]:
    return {"value": None, "availability": "unavailable", "reason": reason}


def _default_gh_api_fetcher(endpoint: str) -> tuple[bool, Any, str]:
    proc = subprocess.run(
        ["gh", "api", endpoint],
        capture_output=True,
        text=True,
        timeout=30,
        check=False,
    )
    if proc.returncode != 0:
        detail = proc.stderr.strip() or proc.stdout.strip() or f"exit {proc.returncode}"
        return False, None, detail
    try:
        return True, json.loads(proc.stdout or "{}"), ""
    except json.JSONDecodeError as exc:
        return False, None, f"invalid json response: {exc}"


def _compile_blocked(pattern: str) -> re.Pattern[str]:
    if "*" in pattern and not pattern.startswith("^") and "\\" not in pattern:
        escaped = re.escape(pattern).replace(r"\*", ".*")
        return re.compile(escaped, re.IGNORECASE)
    return re.compile(pattern, re.IGNORECASE)


def _check_repo_allowed(
    repo: str,
    allowlisted_repos: list[str] | tuple[str, ...] | None,
    blocked_patterns: list[str] | tuple[str, ...],
) -> tuple[bool, str]:
    clean = repo.strip()
    if not REPO_SLUG_RE.match(clean):
        return False, f"invalid owner/repo slug: {clean!r}"
    patterns = [*DEFAULT_BLOCKED_PATTERNS, *blocked_patterns]
    for pat in patterns:
        regex = _compile_blocked(pat)
        if regex.search(clean):
            return False, f"hard-denied by blocked pattern ({regex.pattern})"
    if allowlisted_repos is not None:
        allowed_set = {r.strip().lower() for r in allowlisted_repos if str(r).strip()}
        if clean.lower() not in allowed_set:
            return False, "not in explicit public allowlist (fail-closed)"
    return True, "allowed"


def collect_github_snapshot(
    repos: list[str],
    *,
    allowlisted_repos: list[str] | tuple[str, ...] | None = None,
    blocked_patterns: list[str] | tuple[str, ...] = (),
    include_traffic: bool = True,
    api_fetcher: Callable[[str], tuple[bool, Any, str]] | None = None,
    captured_at_utc: str | None = None,
) -> dict[str, Any]:
    """Collect a safe public GitHub snapshot preserving null for inaccessible metrics."""
    fetcher = api_fetcher or _default_gh_api_fetcher
    captured_at = captured_at_utc or _iso_now()

    snapshots: list[dict[str, Any]] = []
    rejected_repos: list[dict[str, str]] = []

    for repo in repos:
        clean_repo = repo.strip()
        if not clean_repo:
            continue
        ok_policy, reason = _check_repo_allowed(clean_repo, allowlisted_repos, blocked_patterns)
        if not ok_policy:
            rejected_repos.append({"repo": clean_repo, "reason": reason})
            continue

        ok_meta, meta, meta_err = fetcher(f"repos/{clean_repo}")
        if ok_meta and isinstance(meta, dict):
            stars = _metric_available(meta.get("stargazers_count"))
            forks = _metric_available(meta.get("forks_count"))
            open_issues = _metric_available(meta.get("open_issues_count"))
            watchers = _metric_available(meta.get("subscribers_count"))
            pushed_at = meta.get("pushed_at")
            html_url = meta.get("html_url") or f"https://github.com/{clean_repo}"
            visibility = "private" if meta.get("private") else "public"
        else:
            err_msg = meta_err or "repo metadata unavailable"
            stars = _metric_unavailable(err_msg)
            forks = _metric_unavailable(err_msg)
            open_issues = _metric_unavailable(err_msg)
            watchers = _metric_unavailable(err_msg)
            pushed_at = None
            html_url = f"https://github.com/{clean_repo}"
            visibility = "unknown"

        # Fail-closed guard: never emit private repo metrics even if metadata returns private=true
        if visibility == "private":
            rejected_repos.append(
                {"repo": clean_repo, "reason": "repository reported private=true by GitHub API"}
            )
            continue

        ok_rel, rel, rel_err = fetcher(f"repos/{clean_repo}/releases/latest")
        if ok_rel and isinstance(rel, dict) and rel.get("tag_name"):
            latest_release = _metric_available(
                {
                    "tag_name": rel.get("tag_name"),
                    "name": rel.get("name"),
                    "published_at": rel.get("published_at"),
                    "html_url": rel.get("html_url"),
                }
            )
        else:
            latest_release = _metric_unavailable(rel_err or "no published latest release")

        if include_traffic:
            ok_views, views, views_err = fetcher(f"repos/{clean_repo}/traffic/views")
            if ok_views and isinstance(views, dict) and "count" in views and "uniques" in views:
                views_14d = _metric_available(
                    {"count": views["count"], "uniques": views["uniques"]}
                )
            else:
                views_14d = _metric_unavailable(views_err or "traffic views endpoint inaccessible")

            ok_clones, clones, clones_err = fetcher(f"repos/{clean_repo}/traffic/clones")
            if ok_clones and isinstance(clones, dict) and "count" in clones and "uniques" in clones:
                clones_14d = _metric_available(
                    {"count": clones["count"], "uniques": clones["uniques"]}
                )
            else:
                clones_14d = _metric_unavailable(
                    clones_err or "traffic clones endpoint inaccessible"
                )
        else:
            views_14d = _metric_unavailable("traffic collection disabled")
            clones_14d = _metric_unavailable("traffic collection disabled")

        snapshots.append(
            {
                "repo": clean_repo,
                "html_url": html_url,
                "visibility": visibility,
                "pushed_at": pushed_at,
                "stars": stars["value"],
                "forks": forks["value"],
                "open_issues": open_issues["value"],
                "watchers": watchers["value"],
                "latest_release": latest_release["value"],
                "views_14d": views_14d["value"],
                "clones_14d": clones_14d["value"],
                "metrics": {
                    "stars": stars,
                    "forks": forks,
                    "open_issues": open_issues,
                    "watchers": watchers,
                    "latest_release": latest_release,
                    "views_14d": views_14d,
                    "clones_14d": clones_14d,
                },
            }
        )

    return {
        "schema_version": 1,
        "captured_at_utc": captured_at,
        "provenance": "direct_api (GitHub REST API v3)",
        "missing_data_policy": "null-with-unavailable-status-never-zero",
        "repo_count": len(snapshots),
        "rejected_count": len(rejected_repos),
        "repositories": snapshots,
        "rejected_repositories": rejected_repos,
    }


def _extract_numeric_series(samples: list[dict[str, Any]], key: str) -> list[float]:
    values: list[float] = []
    for sample in samples:
        if not isinstance(sample, dict):
            continue
        val = sample.get(key)
        if isinstance(val, (int, float)) and not isinstance(val, bool):
            values.append(float(val))
    return values


def _summarize_arm(samples: list[dict[str, Any]], primary_metric: str) -> dict[str, Any]:
    primary_vals = _extract_numeric_series(samples, primary_metric)
    likes_vals = _extract_numeric_series(samples, "likes")
    bookmarks_vals = _extract_numeric_series(samples, "bookmarks")
    impressions_vals = _extract_numeric_series(samples, "impressions")

    total_likes = sum(likes_vals) if likes_vals else None
    total_bookmarks = sum(bookmarks_vals) if bookmarks_vals else None
    if total_likes is not None and total_likes > 0 and total_bookmarks is not None:
        b2l_ratio: dict[str, Any] = _metric_available(round(total_bookmarks / total_likes, 4))
    else:
        b2l_ratio = _metric_unavailable("requires positive likes and recorded bookmarks")

    per_post_ratios: list[float] = []
    for sample in samples:
        if not isinstance(sample, dict):
            continue
        lk = sample.get("likes")
        bm = sample.get("bookmarks")
        if (
            isinstance(lk, (int, float))
            and not isinstance(lk, bool)
            and lk > 0
            and isinstance(bm, (int, float))
            and not isinstance(bm, bool)
        ):
            per_post_ratios.append(float(bm) / float(lk))

    median_b2l = (
        _metric_available(round(statistics.median(per_post_ratios), 4))
        if per_post_ratios
        else _metric_unavailable("no posts with positive likes and bookmarks")
    )

    return {
        "sample_size": len(primary_vals),
        "raw_record_count": len(samples),
        "primary_metric": primary_metric,
        "median": _metric_available(round(statistics.median(primary_vals), 4))
        if primary_vals
        else _metric_unavailable(f"no numeric observations for {primary_metric}"),
        "mean": _metric_available(round(statistics.mean(primary_vals), 4))
        if primary_vals
        else _metric_unavailable(f"no numeric observations for {primary_metric}"),
        "median_impressions": _metric_available(round(statistics.median(impressions_vals), 2))
        if impressions_vals
        else _metric_unavailable("no impressions recorded"),
        "bookmark_to_like_ratio_aggregate": b2l_ratio,
        "bookmark_to_like_ratio_median": median_b2l,
    }


def evaluate_experiment(
    experiment_id: str,
    hypothesis: str,
    variant_a_samples: list[dict[str, Any]],
    variant_b_samples: list[dict[str, Any]],
    *,
    primary_metric: str = "engagement_rate",
    min_sample_size: int = 10,
    min_relative_lift: float = 0.15,
) -> dict[str, Any]:
    """Evaluate a controlled content experiment with strict sample-size sufficiency guards."""
    if min_sample_size < 1:
        raise ValueError("min_sample_size must be >= 1")

    arm_a = _summarize_arm(variant_a_samples, primary_metric)
    arm_b = _summarize_arm(variant_b_samples, primary_metric)

    n_a = arm_a["sample_size"]
    n_b = arm_b["sample_size"]
    sufficient = n_a >= min_sample_size and n_b >= min_sample_size

    med_a = arm_a["median"]["value"]
    med_b = arm_b["median"]["value"]
    median_delta: float | None = None
    relative_lift: float | None = None
    if med_a is not None and med_b is not None:
        median_delta = round(med_b - med_a, 4)
        if med_a > 0:
            relative_lift = round((med_b - med_a) / med_a, 4)

    if not sufficient:
        decision = "inconclusive"
        statistically_significant = False
        reason = (
            f"insufficient sample size (variant_a={n_a}, variant_b={n_b}, "
            f"required>={min_sample_size} per arm); refusing to declare significance"
        )
    elif median_delta is None:
        decision = "inconclusive"
        statistically_significant = False
        reason = "missing primary metric medians in one or both arms"
    elif relative_lift is not None and abs(relative_lift) >= min_relative_lift:
        leader = "variant_b" if median_delta > 0 else "variant_a"
        decision = f"directional_lead_{leader}"
        statistically_significant = False
        reason = (
            f"sample threshold met (n_a={n_a}, n_b={n_b}) with {relative_lift:+.1%} median lift "
            f"for {leader}; directional signal only (no fabricated p-value)"
        )
    else:
        decision = "no_clear_difference"
        statistically_significant = False
        reason = (
            f"sample threshold met (n_a={n_a}, n_b={n_b}) but median delta is below "
            f"{min_relative_lift:.0%} directional threshold"
        )

    return {
        "experiment_id": experiment_id,
        "hypothesis": hypothesis,
        "primary_metric": primary_metric,
        "min_sample_size": min_sample_size,
        "sufficient_sample_size": sufficient,
        "statistically_significant": statistically_significant,
        "decision": decision,
        "reason": reason,
        "median_delta_b_minus_a": median_delta,
        "relative_lift_b_vs_a": relative_lift,
        "variant_a": arm_a,
        "variant_b": arm_b,
    }


def _load_allowlist_json(path: str) -> tuple[list[str], list[str]]:
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        return [], []
    node = data.get("public_source_allowlist", data)
    if not isinstance(node, dict):
        return [], []
    repos = [str(r) for r in (node.get("repositories") or [])]
    blocked = [str(p) for p in (node.get("blocked_patterns") or [])]
    return repos, blocked


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Deterministic UTM builder, GitHub snapshot collector, and experiment helper."
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_utm = sub.add_parser("build-utm", help="Build a deterministic UTM-tagged URL")
    p_utm.add_argument("--url", required=True)
    p_utm.add_argument("--source", required=True)
    p_utm.add_argument("--medium", required=True)
    p_utm.add_argument("--campaign", required=True)
    p_utm.add_argument("--content")
    p_utm.add_argument("--term")
    p_utm.add_argument("--json", action="store_true")

    p_gh = sub.add_parser("snapshot-github", help="Collect safe public GitHub repo metrics")
    p_gh.add_argument("--repos", required=True, help="Comma-separated owner/repo list")
    p_gh.add_argument("--allowlist", help="Optional JSON file with public_source_allowlist")
    p_gh.add_argument("--no-traffic", action="store_true", help="Skip traffic/views and traffic/clones")
    p_gh.add_argument("--output", help="Optional output file path")
    p_gh.add_argument("--json", action="store_true")

    p_exp = sub.add_parser("evaluate-experiment", help="Evaluate an A/B content experiment JSON")
    p_exp.add_argument("--input", required=True)
    p_exp.add_argument("--min-sample-size", type=int, default=10)
    p_exp.add_argument("--primary-metric", default="engagement_rate")
    p_exp.add_argument("--json", action="store_true")

    args = parser.parse_args(argv)

    if args.command == "build-utm":
        res = build_utm_url(
            args.url,
            utm_source=args.source,
            utm_medium=args.medium,
            utm_campaign=args.campaign,
            utm_content=args.content,
            utm_term=args.term,
        )
        print(json.dumps(res, indent=2))
        return 0

    if args.command == "snapshot-github":
        repos = [r.strip() for r in args.repos.split(",") if r.strip()]
        allow_repos: list[str] | None = None
        blocked: list[str] = []
        if args.allowlist:
            allow_repos, blocked = _load_allowlist_json(args.allowlist)
        res = collect_github_snapshot(
            repos,
            allowlisted_repos=allow_repos,
            blocked_patterns=blocked,
            include_traffic=not args.no_traffic,
        )
        encoded = json.dumps(res, indent=2)
        if args.output:
            Path(args.output).write_text(encoded + "\n", encoding="utf-8")
        print(encoded)
        return 0 if res["rejected_count"] == 0 else 1

    if args.command == "evaluate-experiment":
        doc = json.loads(Path(args.input).read_text(encoding="utf-8"))
        res = evaluate_experiment(
            experiment_id=str(doc.get("experiment_id") or "exp"),
            hypothesis=str(doc.get("hypothesis") or ""),
            variant_a_samples=list(doc.get("variant_a") or []),
            variant_b_samples=list(doc.get("variant_b") or []),
            primary_metric=str(doc.get("primary_metric") or args.primary_metric),
            min_sample_size=int(doc.get("min_sample_size") or args.min_sample_size),
        )
        print(json.dumps(res, indent=2))
        return 0

    return 2


if __name__ == "__main__":
    sys.exit(main())
