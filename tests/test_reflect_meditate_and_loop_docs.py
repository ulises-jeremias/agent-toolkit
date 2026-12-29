"""Tests for core/reflect, core/meditate, and cleaned loop architecture docs (#1899)."""

from __future__ import annotations

import json
import re
from pathlib import Path

import pytest

yaml = pytest.importorskip("yaml")
jsonschema = pytest.importorskip("jsonschema")

REPO = Path(__file__).resolve().parent.parent
REFLECT_SKILL = REPO / "skills" / "core" / "reflect" / "SKILL.md"
MEDITATE_SKILL = REPO / "skills" / "core" / "meditate" / "SKILL.md"
FRONTMATTER_SCHEMA = REPO / "schemas" / "skill-md-frontmatter.schema.json"
UPSTREAM_SCHEMA = REPO / "schemas" / "upstream.schema.json"
LOOPS_DOC = REPO / "docs" / "LOOPS.md"
LOOP_RUNNER_DOC = REPO / "docs" / "LOOP_RUNNER_DESIGN.md"


def _split_frontmatter(path: Path) -> tuple[dict, str]:
    text = path.read_text(encoding="utf-8")
    match = re.match(r"^---\n(.*?)\n---\n(.*)$", text, re.DOTALL)
    assert match, f"{path}: missing YAML frontmatter"
    return yaml.safe_load(match.group(1)), match.group(2)


def test_reflect_and_meditate_frontmatter_and_contracts() -> None:
    schema = json.loads(FRONTMATTER_SCHEMA.read_text(encoding="utf-8"))
    upstream = json.loads(UPSTREAM_SCHEMA.read_text(encoding="utf-8"))
    validator_cls = jsonschema.validators.validator_for(schema)

    try:
        from referencing import Registry, Resource

        registry = Registry().with_resource(
            "upstream.schema.json", Resource.from_contents(upstream)
        )
        validator = validator_cls(schema, registry=registry)
    except ImportError:
        validator = None

    for path, expected_name in ((REFLECT_SKILL, "reflect"), (MEDITATE_SKILL, "meditate")):
        assert path.is_file(), f"missing {path}"
        text = path.read_text(encoding="utf-8")
        assert "\u2014" not in text, f"{path}: em-dash forbidden"
        assert "\u2013" not in text, f"{path}: en-dash forbidden"
        fm, body = _split_frontmatter(path)
        assert fm["name"] == expected_name
        assert fm["origin"] == {"type": "first-party"}
        assert body.strip()
        if validator is not None:
            validator.validate(fm)

    reflect_text = REFLECT_SKILL.read_text(encoding="utf-8")
    assert "## Structured Findings" in reflect_text
    assert "project_memories" in reflect_text
    assert "AGENTS.md" in reflect_text

    meditate_text = MEDITATE_SKILL.read_text(encoding="utf-8")
    assert "Curator Gate" in meditate_text
    assert "base_hash" in meditate_text
    assert "veasel eval score" in meditate_text
    assert "pass@k" in meditate_text
    assert "pass^k" in meditate_text


def test_reflect_and_meditate_synced_in_plugins() -> None:
    for skill, src in (("reflect", REFLECT_SKILL), ("meditate", MEDITATE_SKILL)):
        expected = src.read_text(encoding="utf-8")
        for plugin in ("agent-toolkit-core", "agent-toolkit-complete"):
            compiled = REPO / "plugins" / plugin / "skills" / skill / "SKILL.md"
            assert compiled.is_file(), f"missing {compiled}"
            assert compiled.read_text(encoding="utf-8") == expected


def test_loop_docs_have_no_stale_v_runner_file_references() -> None:
    for doc in (LOOPS_DOC, LOOP_RUNNER_DOC):
        text = doc.read_text(encoding="utf-8")
        assert "loop.v" not in text, f"{doc} still references deleted loop.v"
        assert "workflow.v" not in text, f"{doc} still references deleted workflow.v"
        assert "Veasel" in text, f"{doc} should document Veasel runtime ownership"
        assert "\u2014" not in text, f"{doc}: em-dash forbidden"
        assert "\u2013" not in text, f"{doc}: en-dash forbidden"
