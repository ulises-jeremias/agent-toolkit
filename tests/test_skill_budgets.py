"""Skill token/line budgets, progressive-disclosure frontmatter, and cross-harness portability CI."""

from __future__ import annotations

import re
from pathlib import Path

import pytest

yaml = pytest.importorskip("yaml")

REPO = Path(__file__).resolve().parent.parent
SKILLS_DIR = REPO / "skills"
PLUGINS_DIR = REPO / "plugins"
EVAL_RUNNER_PATH = REPO / "scripts" / "eval-runner.py"

DEFAULT_MAX_LINES = 500
DEFAULT_MAX_EST_TOKENS = 5500
MAX_FRONTMATTER_CHARS = 2400
MAX_DESCRIPTION_CHARS = 1000
MAX_WORK_SKILL_LINES = 250

# Bounded legacy/vendored allowlist so upstream checksum-locked skills keep their
# exact provenance digests while preventing any unbounded growth or new bloat.
LEGACY_SIZE_ALLOWLIST: dict[str, tuple[int, int]] = {
    "design/scroll-world": (850, 13000),
    "design/figma-create-design-system-rules": (560, 5500),
}

PLACEHOLDER_DESCRIPTIONS = {"", "-", "tbd", "todo", "wip"}


def _split_frontmatter(text: str) -> tuple[str, str]:
    match = re.match(r"^---\n(.*?)\n---\n(.*)$", text, re.DOTALL)
    assert match, "SKILL.md must start with YAML frontmatter delimited by ---"
    return match.group(1), match.group(2)


def test_all_skills_have_valid_progressive_disclosure_frontmatter() -> None:
    skill_files = sorted(SKILLS_DIR.rglob("SKILL.md"))
    assert len(skill_files) >= 119, f"expected >=119 skills, found {len(skill_files)}"

    for path in skill_files:
        rel_id = path.relative_to(SKILLS_DIR).parent.as_posix()
        text = path.read_text(encoding="utf-8")
        fm_raw, body = _split_frontmatter(text)
        assert len(fm_raw) <= MAX_FRONTMATTER_CHARS, (
            f"{rel_id}: frontmatter is {len(fm_raw)} chars > {MAX_FRONTMATTER_CHARS} "
            "(move procedural detail into body or references/)"
        )

        fm = yaml.safe_load(fm_raw)
        assert isinstance(fm, dict), f"{rel_id}: frontmatter must parse as YAML mapping"

        name = str(fm.get("name", "")).strip()
        assert name == path.parent.name, (
            f"{rel_id}: frontmatter name {name!r} != directory {path.parent.name!r}"
        )
        assert re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", name), (
            f"{rel_id}: skill name {name!r} must be kebab-case"
        )

        desc = str(fm.get("description", "")).strip()
        assert desc.lower() not in PLACEHOLDER_DESCRIPTIONS, (
            f"{rel_id}: description must not be empty or placeholder ({desc!r})"
        )
        assert len(desc) <= MAX_DESCRIPTION_CHARS, (
            f"{rel_id}: description is {len(desc)} chars > {MAX_DESCRIPTION_CHARS} "
            "(keep startup summary concise for progressive disclosure)"
        )
        assert body.strip(), f"{rel_id}: markdown body must not be empty"


def test_all_skills_stay_within_line_and_token_budgets() -> None:
    violations: list[str] = []
    for path in sorted(SKILLS_DIR.rglob("SKILL.md")):
        rel_id = path.relative_to(SKILLS_DIR).parent.as_posix()
        text = path.read_text(encoding="utf-8")
        line_count = len(text.splitlines())
        est_tokens = len(text) // 4
        max_lines, max_tokens = LEGACY_SIZE_ALLOWLIST.get(
            rel_id, (DEFAULT_MAX_LINES, DEFAULT_MAX_EST_TOKENS)
        )
        if line_count > max_lines or est_tokens > max_tokens:
            violations.append(
                f"{rel_id}: {line_count} lines (max {max_lines}), ~{est_tokens} tokens (max {max_tokens})"
            )

    assert not violations, "Skill budget violations:\n  " + "\n  ".join(violations)


def test_work_skill_remains_concise_and_synced_across_harnesses() -> None:
    work_skill = SKILLS_DIR / "core" / "work" / "SKILL.md"
    text = work_skill.read_text(encoding="utf-8")
    lines = len(text.splitlines())
    assert lines <= MAX_WORK_SKILL_LINES, (
        f"core/work/SKILL.md grew to {lines} lines > {MAX_WORK_SKILL_LINES}"
    )

    for plugin in ("agent-toolkit-core", "agent-toolkit-complete"):
        compiled = PLUGINS_DIR / plugin / "skills" / "work" / "SKILL.md"
        assert compiled.is_file(), f"missing compiled plugin skill: {compiled}"
        assert compiled.read_text(encoding="utf-8") == text, (
            f"{compiled} out of sync with skills/core/work/SKILL.md (run agent-toolkit build)"
        )
