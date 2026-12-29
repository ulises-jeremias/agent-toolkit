#!/usr/bin/env python3
"""Deterministic OSS content opportunity model, scorer, deduplicator, and lifecycle guard.

Zero external dependencies (Python 3 standard library only). No user-specific or
brand-specific configuration is hardcoded here; allowlists, blocked patterns,
weights, and recent promotion history are supplied at runtime.

Usage:
  opportunity_scorer.py score --input PATH [--allowlist PATH] [--recent PATH] [--weights PATH] [--json]
  opportunity_scorer.py deduplicate --input PATH [--json]
  opportunity_scorer.py validate-transition --from STATE --to STATE [--verification STATUS] [--evidence-count N] [--json]
  opportunity_scorer.py check-policy --repo OWNER/REPO [--url URL] --allowlist PATH [--json]
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import sys
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

EDITORIAL_LIFECYCLE_STATES: tuple[str, ...] = (
    "DISCOVERED",
    "EVIDENCE_COLLECTED",
    "SCORED",
    "DRAFTED",
    "FACT_CHECKED",
    "ASSETS_READY",
    "REVIEW_READY",
    "APPROVED",
    "SCHEDULED",
    "PUBLISHED",
    "MEASURED",
    "LEARNED",
)

EDITORIAL_STATE_INDEX: dict[str, int] = {
    state: idx for idx, state in enumerate(EDITORIAL_LIFECYCLE_STATES)
}

VALID_VERIFICATION_STATUSES: tuple[str, ...] = (
    "verified",
    "partially_verified",
    "unverified",
    "rejected",
)

VERIFICATION_MULTIPLIERS: dict[str, float] = {
    "verified": 1.0,
    "partially_verified": 0.75,
    "unverified": 0.35,
    "rejected": 0.0,
}

DEFAULT_SCORING_WEIGHTS: dict[str, float] = {
    "novelty": 0.22,
    "educational_value": 0.22,
    "visual_potential": 0.16,
    "reproducibility": 0.15,
    "timeliness": 0.13,
    "conversion_opportunity": 0.12,
}

DEFAULT_BLOCKED_PATTERNS: tuple[str, ...] = (
    r"(^|/)private(/|-|_|$)",
    r"(^|/)client(/|-|_|$)",
    r"\.audit-private",
    r"private-client",
    r"internal-workstation",
)

SHA_RE = re.compile(r"^[0-9a-f]{7,40}$")
REPO_SLUG_RE = re.compile(r"^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$")
WORD_TOKEN_RE = re.compile(r"[a-z0-9]+")


@dataclass
class ContentOpportunity:
    """Structured representation of a verifiable OSS content opportunity."""

    id: str
    source_repo: str
    source_url: str
    commit_sha: str
    project: str
    technical_achievement: str
    supporting_evidence: list[Any]
    audience: list[str]
    hook: str
    novelty: float
    educational_value: float
    visual_potential: float
    reproducibility: float
    timeliness: float
    conversion_opportunity: float
    claim_verification_status: str = "unverified"
    suggested_formats: list[str] = field(default_factory=list)
    suggested_platforms: list[str] = field(default_factory=list)
    required_assets: list[str] = field(default_factory=list)
    editorial_status: str = "DISCOVERED"
    publication_history: list[dict[str, Any]] = field(default_factory=list)
    topics: list[str] = field(default_factory=list)

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> ContentOpportunity:
        return cls(
            id=str(data.get("id") or "").strip(),
            source_repo=str(data.get("source_repo") or "").strip(),
            source_url=str(data.get("source_url") or "").strip(),
            commit_sha=str(data.get("commit_sha") or "").strip().lower(),
            project=str(data.get("project") or "").strip(),
            technical_achievement=str(data.get("technical_achievement") or "").strip(),
            supporting_evidence=list(data.get("supporting_evidence") or []),
            audience=[str(a) for a in (data.get("audience") or [])],
            hook=str(data.get("hook") or "").strip(),
            novelty=float(data.get("novelty", 0.0)),
            educational_value=float(data.get("educational_value", 0.0)),
            visual_potential=float(data.get("visual_potential", 0.0)),
            reproducibility=float(data.get("reproducibility", 0.0)),
            timeliness=float(data.get("timeliness", 0.0)),
            conversion_opportunity=float(data.get("conversion_opportunity", 0.0)),
            claim_verification_status=str(
                data.get("claim_verification_status") or "unverified"
            ).strip(),
            suggested_formats=[str(f) for f in (data.get("suggested_formats") or [])],
            suggested_platforms=[str(p) for p in (data.get("suggested_platforms") or [])],
            required_assets=[str(a) for a in (data.get("required_assets") or [])],
            editorial_status=str(data.get("editorial_status") or "DISCOVERED").strip(),
            publication_history=list(data.get("publication_history") or []),
            topics=[str(t) for t in (data.get("topics") or [])],
        )

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)

    def validate(self) -> list[dict[str, str]]:
        issues: list[dict[str, str]] = []
        if not self.id:
            issues.append({"field": "id", "detail": "id is required"})
        if not self.source_repo or not REPO_SLUG_RE.match(self.source_repo):
            issues.append(
                {
                    "field": "source_repo",
                    "detail": f"source_repo {self.source_repo!r} must be in owner/repo format",
                }
            )
        if not self.source_url.startswith(("https://", "http://")):
            issues.append(
                {"field": "source_url", "detail": "source_url must start with http:// or https://"}
            )
        if self.commit_sha and not SHA_RE.match(self.commit_sha):
            issues.append(
                {
                    "field": "commit_sha",
                    "detail": f"commit_sha {self.commit_sha!r} must be 7-40 lowercase hex chars",
                }
            )
        if not self.project:
            issues.append({"field": "project", "detail": "project is required"})
        if not self.technical_achievement:
            issues.append(
                {"field": "technical_achievement", "detail": "technical_achievement is required"}
            )
        if self.claim_verification_status not in VALID_VERIFICATION_STATUSES:
            issues.append(
                {
                    "field": "claim_verification_status",
                    "detail": f"invalid verification status {self.claim_verification_status!r}",
                }
            )
        if self.editorial_status not in EDITORIAL_STATE_INDEX:
            issues.append(
                {
                    "field": "editorial_status",
                    "detail": f"invalid editorial_status {self.editorial_status!r}",
                }
            )
        for factor in DEFAULT_SCORING_WEIGHTS:
            val = getattr(self, factor)
            if math.isnan(val) or val < 0.0 or val > 10.0:
                issues.append(
                    {
                        "field": factor,
                        "detail": f"{factor} must be between 0.0 and 10.0 (got {val})",
                    }
                )
        return issues


def _compile_blocked_pattern(pattern: str) -> re.Pattern[str]:
    if "*" in pattern and not pattern.startswith("^") and "\\" not in pattern:
        escaped = re.escape(pattern).replace(r"\*", ".*")
        return re.compile(escaped, re.IGNORECASE)
    return re.compile(pattern, re.IGNORECASE)


def check_source_policy(
    source_repo: str,
    *,
    source_url: str = "",
    allowlisted_repos: list[str] | tuple[str, ...] = (),
    allowlisted_websites: list[str] | tuple[str, ...] = (),
    blocked_patterns: list[str] | tuple[str, ...] = DEFAULT_BLOCKED_PATTERNS,
) -> dict[str, Any]:
    """Fail-closed allowlist and blocked-pattern verification for a candidate source."""
    repo_clean = source_repo.strip()
    url_clean = source_url.strip()
    combined_blocked = list(DEFAULT_BLOCKED_PATTERNS)
    for pat in blocked_patterns:
        s = str(pat).strip()
        if s and s not in combined_blocked:
            combined_blocked.append(s)

    compiled = [_compile_blocked_pattern(p) for p in combined_blocked]
    for target_label, target_value in (("source_repo", repo_clean), ("source_url", url_clean)):
        if not target_value:
            continue
        for regex in compiled:
            if regex.search(target_value):
                return {
                    "allowed": False,
                    "reason": f"hard-denied by blocked pattern ({regex.pattern}) on {target_label}",
                    "source_repo": repo_clean,
                    "source_url": url_clean,
                }

    allowed_repos_lower = {r.strip().lower() for r in allowlisted_repos if str(r).strip()}
    allowed_sites_lower = tuple(
        w.strip().lower().rstrip("/") for w in allowlisted_websites if str(w).strip()
    )

    if repo_clean.lower() in allowed_repos_lower:
        return {
            "allowed": True,
            "reason": "matched explicit repository allowlist",
            "source_repo": repo_clean,
            "source_url": url_clean,
        }

    if url_clean and any(
        url_clean.lower() == site or url_clean.lower().startswith(site + "/")
        for site in allowed_sites_lower
    ):
        return {
            "allowed": True,
            "reason": "matched explicit website allowlist",
            "source_repo": repo_clean,
            "source_url": url_clean,
        }

    return {
        "allowed": False,
        "reason": "not in explicit public source allowlist (fail-closed)",
        "source_repo": repo_clean,
        "source_url": url_clean,
    }


def validate_lifecycle_transition(
    current_state: str,
    target_state: str,
    *,
    claim_verification_status: str = "unverified",
    supporting_evidence_count: int = 0,
    allow_skip: bool = False,
) -> dict[str, Any]:
    """Validate editorial lifecycle state transitions and mandatory gate preconditions."""
    if current_state not in EDITORIAL_STATE_INDEX:
        return {
            "valid": False,
            "from": current_state,
            "to": target_state,
            "reason": f"unknown current state {current_state!r}",
        }
    if target_state not in EDITORIAL_STATE_INDEX:
        return {
            "valid": False,
            "from": current_state,
            "to": target_state,
            "reason": f"unknown target state {target_state!r}",
        }

    cur_idx = EDITORIAL_STATE_INDEX[current_state]
    tgt_idx = EDITORIAL_STATE_INDEX[target_state]

    if tgt_idx == cur_idx:
        return {
            "valid": False,
            "from": current_state,
            "to": target_state,
            "reason": "no-op transition to the same editorial state",
        }
    if tgt_idx < cur_idx:
        return {
            "valid": False,
            "from": current_state,
            "to": target_state,
            "reason": f"backward transition from {current_state} to {target_state} is not allowed",
        }
    if not allow_skip and tgt_idx != cur_idx + 1:
        expected = EDITORIAL_LIFECYCLE_STATES[cur_idx + 1]
        return {
            "valid": False,
            "from": current_state,
            "to": target_state,
            "reason": f"cannot skip states from {current_state} to {target_state}; expected {expected}",
        }

    if tgt_idx >= EDITORIAL_STATE_INDEX["EVIDENCE_COLLECTED"] and supporting_evidence_count <= 0:
        return {
            "valid": False,
            "from": current_state,
            "to": target_state,
            "reason": f"state {target_state} requires at least one supporting evidence item",
        }

    if (
        tgt_idx >= EDITORIAL_STATE_INDEX["FACT_CHECKED"]
        and claim_verification_status != "verified"
    ):
        return {
            "valid": False,
            "from": current_state,
            "to": target_state,
            "reason": (
                f"state {target_state} requires claim_verification_status == 'verified' "
                f"(got {claim_verification_status!r})"
            ),
        }

    return {
        "valid": True,
        "from": current_state,
        "to": target_state,
        "reason": f"valid lifecycle transition {current_state} -> {target_state}",
    }


def normalize_url_for_dedup(url: str) -> str:
    """Strip fragments, trailing slashes, and utm_* params for deterministic dedup."""
    raw = url.strip()
    if not raw:
        return ""
    parts = urlsplit(raw)
    clean_query = [
        (k, v) for k, v in parse_qsl(parts.query, keep_blank_values=False) if not k.lower().startswith("utm_")
    ]
    clean_query.sort()
    path = parts.path.rstrip("/")
    return urlunsplit(
        (parts.scheme.lower(), parts.netloc.lower(), path, urlencode(clean_query), "")
    )


def normalize_title_for_dedup(title: str) -> str:
    return " ".join(WORD_TOKEN_RE.findall(title.lower()))


def _parse_iso_dt(value: str | None) -> datetime | None:
    if not value:
        return None
    cleaned = value.strip()
    if cleaned.endswith("Z"):
        cleaned = cleaned[:-1] + "+00:00"
    try:
        dt = datetime.fromisoformat(cleaned)
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def compute_fatigue_decay(
    project: str,
    topics: list[str],
    recent_promotions: list[dict[str, Any]] | None = None,
    *,
    reference_time: datetime | None = None,
    half_life_days: float = 7.0,
    project_penalty_weight: float = 0.14,
    topic_penalty_weight: float = 0.08,
    min_multiplier: float = 0.45,
) -> dict[str, Any]:
    """Compute explainable topic-fatigue decay multiplier in [min_multiplier, 1.0]."""
    if not recent_promotions:
        return {
            "multiplier": 1.0,
            "project_decay_load": 0.0,
            "topic_decay_load": 0.0,
            "matched_promotions": 0,
            "reasons": ["no recent promotions recorded"],
        }

    now = reference_time or datetime.now(timezone.utc)
    proj_norm = project.strip().lower()
    topic_set = {t.strip().lower() for t in topics if t.strip()}

    project_load = 0.0
    topic_load = 0.0
    matched = 0
    reasons: list[str] = []

    for promo in recent_promotions:
        if not isinstance(promo, dict):
            continue
        promo_proj = str(promo.get("project") or "").strip().lower()
        promo_topics = {
            str(t).strip().lower() for t in (promo.get("topics") or []) if str(t).strip()
        }
        days_ago: float
        if "days_ago" in promo and isinstance(promo["days_ago"], (int, float)):
            days_ago = max(0.0, float(promo["days_ago"]))
        else:
            dt = _parse_iso_dt(str(promo.get("published_at") or ""))
            if dt is None:
                days_ago = 0.0
            else:
                days_ago = max(0.0, (now - dt).total_seconds() / 86400.0)

        recency_weight = math.pow(0.5, days_ago / max(half_life_days, 0.1))
        hit = False
        if promo_proj and promo_proj == proj_norm:
            project_load += recency_weight
            hit = True
            reasons.append(
                f"same project '{promo_proj}' promoted {days_ago:.1f}d ago (recency={recency_weight:.3f})"
            )
        overlap = topic_set & promo_topics
        if overlap:
            topic_load += recency_weight * (len(overlap) / max(len(topic_set), 1))
            hit = True
            reasons.append(
                f"topic overlap {sorted(overlap)} promoted {days_ago:.1f}d ago (recency={recency_weight:.3f})"
            )
        if hit:
            matched += 1

    raw_multiplier = 1.0 - (project_load * project_penalty_weight) - (topic_load * topic_penalty_weight)
    clamped = round(max(min_multiplier, min(1.0, raw_multiplier)), 4)
    if not reasons:
        reasons.append("no recent project or topic overlap")

    return {
        "multiplier": clamped,
        "project_decay_load": round(project_load, 4),
        "topic_decay_load": round(topic_load, 4),
        "matched_promotions": matched,
        "reasons": reasons,
    }


def normalize_weights(weights: dict[str, float] | None = None) -> dict[str, float]:
    source = dict(DEFAULT_SCORING_WEIGHTS)
    if weights:
        for k, v in weights.items():
            if k in source:
                source[k] = float(v)
    total = sum(source.values())
    if total <= 0.0:
        raise ValueError("Scoring weights must sum to a positive value.")
    return {k: round(v / total, 6) for k, v in source.items()}


def score_opportunity(
    opportunity: ContentOpportunity | dict[str, Any],
    *,
    weights: dict[str, float] | None = None,
    recent_promotions: list[dict[str, Any]] | None = None,
    reference_time: datetime | None = None,
    allowlisted_repos: list[str] | tuple[str, ...] | None = None,
    allowlisted_websites: list[str] | tuple[str, ...] = (),
    blocked_patterns: list[str] | tuple[str, ...] = DEFAULT_BLOCKED_PATTERNS,
) -> dict[str, Any]:
    """Compute transparent multi-factor score with verification and fatigue decay."""
    opp = (
        opportunity
        if isinstance(opportunity, ContentOpportunity)
        else ContentOpportunity.from_dict(opportunity)
    )
    validation_issues = opp.validate()
    norm_weights = normalize_weights(weights)

    policy_result: dict[str, Any] | None = None
    if allowlisted_repos is not None:
        policy_result = check_source_policy(
            opp.source_repo,
            source_url=opp.source_url,
            allowlisted_repos=allowlisted_repos,
            allowlisted_websites=allowlisted_websites,
            blocked_patterns=blocked_patterns,
        )

    contributions: dict[str, dict[str, float]] = {}
    weighted_sum_10 = 0.0
    for factor, weight in norm_weights.items():
        raw_val = max(0.0, min(10.0, float(getattr(opp, factor))))
        contrib = raw_val * weight * 10.0
        weighted_sum_10 += contrib
        contributions[factor] = {
            "raw": round(raw_val, 3),
            "weight": round(weight, 4),
            "weighted_points": round(contrib, 3),
        }

    raw_score_100 = round(weighted_sum_10, 2)
    ver_mult = VERIFICATION_MULTIPLIERS.get(opp.claim_verification_status, 0.35)
    fatigue = compute_fatigue_decay(
        opp.project,
        opp.topics,
        recent_promotions=recent_promotions,
        reference_time=reference_time,
    )

    policy_blocked = policy_result is not None and not policy_result["allowed"]
    if policy_blocked:
        final_score = 0.0
    else:
        final_score = round(raw_score_100 * ver_mult * fatigue["multiplier"], 2)

    record = opp.to_dict()
    record["score"] = final_score
    record["score_breakdown"] = {
        "raw_weighted_score": raw_score_100,
        "weights": norm_weights,
        "factors": contributions,
        "verification_status": opp.claim_verification_status,
        "verification_multiplier": ver_mult,
        "fatigue_decay": fatigue,
        "policy_check": policy_result,
        "validation_issues": validation_issues,
        "final_score": final_score,
    }
    return record


def deduplicate_opportunities(
    opportunities: list[ContentOpportunity | dict[str, Any]],
) -> dict[str, Any]:
    """Deduplicate opportunities by normalized source_url, commit_sha, and normalized title."""
    seen_urls: dict[str, str] = {}
    seen_shas: dict[str, str] = {}
    seen_titles: dict[str, str] = {}

    unique: list[dict[str, Any]] = []
    duplicates: list[dict[str, Any]] = []

    for raw in opportunities:
        item = raw.to_dict() if isinstance(raw, ContentOpportunity) else dict(raw)
        item_id = str(item.get("id") or "")
        repo = str(item.get("source_repo") or "").strip().lower()
        norm_url = normalize_url_for_dedup(str(item.get("source_url") or ""))
        sha = str(item.get("commit_sha") or "").strip().lower()
        sha_key = f"{repo}:{sha[:12]}" if sha else ""
        title_key = normalize_title_for_dedup(str(item.get("technical_achievement") or ""))

        dup_reason: str | None = None
        duplicate_of: str | None = None

        if norm_url and norm_url in seen_urls:
            dup_reason = "duplicate_source_url"
            duplicate_of = seen_urls[norm_url]
        elif sha_key and sha_key in seen_shas:
            dup_reason = "duplicate_commit_sha"
            duplicate_of = seen_shas[sha_key]
        elif title_key and title_key in seen_titles:
            dup_reason = "duplicate_normalized_title"
            duplicate_of = seen_titles[title_key]

        if dup_reason:
            duplicates.append(
                {
                    "id": item_id,
                    "duplicate_of": duplicate_of,
                    "reason": dup_reason,
                    "source_url": item.get("source_url"),
                    "commit_sha": sha,
                    "technical_achievement": item.get("technical_achievement"),
                }
            )
            continue

        if norm_url:
            seen_urls[norm_url] = item_id
        if sha_key:
            seen_shas[sha_key] = item_id
        if title_key:
            seen_titles[title_key] = item_id
        item["dedup_fingerprint"] = hashlib.sha256(
            f"{norm_url}|{sha_key}|{title_key}".encode("utf-8")
        ).hexdigest()[:16]
        unique.append(item)

    return {
        "unique_count": len(unique),
        "duplicate_count": len(duplicates),
        "unique": unique,
        "duplicates": duplicates,
    }


def rank_opportunities(
    opportunities: list[ContentOpportunity | dict[str, Any]],
    *,
    weights: dict[str, float] | None = None,
    recent_promotions: list[dict[str, Any]] | None = None,
    reference_time: datetime | None = None,
    allowlisted_repos: list[str] | tuple[str, ...] | None = None,
    allowlisted_websites: list[str] | tuple[str, ...] = (),
    blocked_patterns: list[str] | tuple[str, ...] = DEFAULT_BLOCKED_PATTERNS,
    deduplicate: bool = True,
) -> dict[str, Any]:
    """Score, optionally filter and deduplicate, and rank opportunities descending."""
    scored = [
        score_opportunity(
            opp,
            weights=weights,
            recent_promotions=recent_promotions,
            reference_time=reference_time,
            allowlisted_repos=allowlisted_repos,
            allowlisted_websites=allowlisted_websites,
            blocked_patterns=blocked_patterns,
        )
        for opp in opportunities
    ]

    rejected: list[dict[str, Any]] = []
    eligible: list[dict[str, Any]] = []
    for item in scored:
        policy = item["score_breakdown"]["policy_check"]
        if policy is not None and not policy["allowed"]:
            rejected.append(
                {
                    "id": item["id"],
                    "source_repo": item["source_repo"],
                    "reason": policy["reason"],
                }
            )
        else:
            eligible.append(item)

    eligible.sort(key=lambda x: (-x["score"], x["id"]))

    duplicates: list[dict[str, Any]] = []
    if deduplicate:
        dedup_res = deduplicate_opportunities(eligible)
        ranked = dedup_res["unique"]
        duplicates = dedup_res["duplicates"]
    else:
        ranked = eligible

    for idx, item in enumerate(ranked, start=1):
        item["rank"] = idx

    return {
        "total_input": len(opportunities),
        "ranked_count": len(ranked),
        "rejected_count": len(rejected),
        "duplicate_count": len(duplicates),
        "weights": normalize_weights(weights),
        "opportunities": ranked,
        "rejected": rejected,
        "duplicates": duplicates,
    }


def _load_json(path: str) -> Any:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def _extract_allowlist(data: Any) -> tuple[list[str], list[str], list[str]]:
    if not isinstance(data, dict):
        return [], [], list(DEFAULT_BLOCKED_PATTERNS)
    node = data.get("public_source_allowlist", data)
    if not isinstance(node, dict):
        return [], [], list(DEFAULT_BLOCKED_PATTERNS)
    repos = [str(r) for r in (node.get("repositories") or [])]
    sites = [str(w) for w in (node.get("websites") or [])]
    blocked = [str(p) for p in (node.get("blocked_patterns") or [])]
    return repos, sites, blocked


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Deterministic OSS content opportunity scorer.")
    sub = parser.add_subparsers(dest="command", required=True)

    p_score = sub.add_parser("score", help="Score, deduplicate, and rank opportunities JSON")
    p_score.add_argument("--input", required=True, help="Path to JSON list or {opportunities: []}")
    p_score.add_argument("--allowlist", help="Optional JSON file with public_source_allowlist")
    p_score.add_argument("--recent", help="Optional JSON file with recent promotion history")
    p_score.add_argument("--weights", help="Optional JSON file with custom factor weights")
    p_score.add_argument("--no-dedup", action="store_true", help="Disable deduplication")
    p_score.add_argument("--output", help="Optional output path to write JSON")
    p_score.add_argument("--json", action="store_true", help="Emit JSON output")

    p_dedup = sub.add_parser("deduplicate", help="Deduplicate opportunities JSON")
    p_dedup.add_argument("--input", required=True)
    p_dedup.add_argument("--json", action="store_true")

    p_trans = sub.add_parser("validate-transition", help="Validate editorial lifecycle transition")
    p_trans.add_argument("--from", dest="current_state", required=True)
    p_trans.add_argument("--to", dest="target_state", required=True)
    p_trans.add_argument("--verification", default="verified")
    p_trans.add_argument("--evidence-count", type=int, default=1)
    p_trans.add_argument("--allow-skip", action="store_true")
    p_trans.add_argument("--json", action="store_true")

    p_pol = sub.add_parser("check-policy", help="Check fail-closed allowlist policy")
    p_pol.add_argument("--repo", required=True)
    p_pol.add_argument("--url", default="")
    p_pol.add_argument("--allowlist", required=True)
    p_pol.add_argument("--json", action="store_true")

    args = parser.parse_args(argv)

    if args.command == "score":
        raw = _load_json(args.input)
        items = raw.get("opportunities", []) if isinstance(raw, dict) else raw
        allow_repos: list[str] | None = None
        allow_sites: list[str] = []
        blocked: list[str] = list(DEFAULT_BLOCKED_PATTERNS)
        if args.allowlist:
            allow_repos, allow_sites, extra_blocked = _extract_allowlist(_load_json(args.allowlist))
            blocked.extend(extra_blocked)
        recent = _load_json(args.recent) if args.recent else None
        weights = _load_json(args.weights) if args.weights else None
        result = rank_opportunities(
            items,
            weights=weights,
            recent_promotions=recent,
            allowlisted_repos=allow_repos,
            allowlisted_websites=allow_sites,
            blocked_patterns=blocked,
            deduplicate=not args.no_dedup,
        )
        encoded = json.dumps(result, indent=2)
        if args.output:
            Path(args.output).write_text(encoded + "\n", encoding="utf-8")
        print(encoded)
        return 0

    if args.command == "deduplicate":
        raw = _load_json(args.input)
        items = raw.get("opportunities", []) if isinstance(raw, dict) else raw
        result = deduplicate_opportunities(items)
        print(json.dumps(result, indent=2))
        return 0

    if args.command == "validate-transition":
        result = validate_lifecycle_transition(
            args.current_state,
            args.target_state,
            claim_verification_status=args.verification,
            supporting_evidence_count=args.evidence_count,
            allow_skip=args.allow_skip,
        )
        print(json.dumps(result, indent=2))
        return 0 if result["valid"] else 1

    if args.command == "check-policy":
        allow_repos, allow_sites, extra_blocked = _extract_allowlist(_load_json(args.allowlist))
        result = check_source_policy(
            args.repo,
            source_url=args.url,
            allowlisted_repos=allow_repos,
            allowlisted_websites=allow_sites,
            blocked_patterns=[*DEFAULT_BLOCKED_PATTERNS, *extra_blocked],
        )
        print(json.dumps(result, indent=2))
        return 0 if result["allowed"] else 1

    return 2


if __name__ == "__main__":
    sys.exit(main())
