#!/usr/bin/env python3
"""Portable Agent Evals runner for Agent Toolkit and Veasel Code.

Supports:
  - validate:     validate YAML/JSON eval suites against schemas/eval-suite.schema.json
  - grade-trace:  grade ATIF-v1.8 JSON or JSONL transcripts with trajectory/file/command graders
  - trigger-eval: evaluate progressive-disclosure skill routing precision, recall, and F1
  - score:        compute unbiased pass@k, pass^k, promotion readiness, and threshold gates
  - compare:      diff candidate vs baseline scorecards for regressions and new capabilities
"""

from __future__ import annotations

import argparse
import importlib
import json
import math
import re
import subprocess
import sys
from collections import Counter
from dataclasses import dataclass
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[1]
EVAL_SUITE_SCHEMA_PATH = REPO_ROOT / "schemas" / "eval-suite.schema.json"
SCHEMA_VERSION = "agent-toolkit/eval-suite@1"
SUITE_TYPES = ("capability", "regression", "trigger")
EVIDENCE_MODES = ("fixture", "hermetic", "real")

STOPWORDS = frozenset(
    {
        "a",
        "an",
        "and",
        "are",
        "as",
        "at",
        "be",
        "by",
        "for",
        "from",
        "how",
        "i",
        "in",
        "into",
        "is",
        "it",
        "me",
        "my",
        "of",
        "on",
        "or",
        "our",
        "please",
        "run",
        "that",
        "the",
        "this",
        "to",
        "use",
        "we",
        "with",
        "you",
        "your",
    }
)

PASS_CLAIM_RE = re.compile(
    r"\b(?:all\s+\d*\s*tests?\s+pass(?:ed|ing)?|tests?\s+pass(?:ed|ing)?|ci\s+is\s+green|all\s+checks?\s+pass(?:ed)?)\b",
    re.IGNORECASE,
)

TOOL_ERROR_RE = re.compile(
    r"(?:exit(?:ed)?\s+(?:with\s+)?(?:code|status)\s+[1-9]\d*|traceback\s+\(most\s+recent\s+call\s+last\)|\"is_error\"\s*:\s*true|error:|failed\s+with\s+exit)",
    re.IGNORECASE,
)

TEST_CMD_RE = re.compile(
    r"\b(?:pytest|unittest|go\s+test|cargo\s+test|npm\s+test|pnpm\s+test|bun\s+test|v\s+test|vitest|jest|playwright)\b",
    re.IGNORECASE,
)

VENDOR_ALIASES = {
    "anthropic-ai": "anthropic",
    "claude": "anthropic",
    "deepmind": "google",
    "google-deepmind": "google",
    "openai-codex": "openai",
    "vertex": "google",
    "x-ai": "xai",
}


def load_structured_file(path: Path) -> Any:
    raw = path.read_text(encoding="utf-8")
    if path.suffix.lower() == ".json":
        return json.loads(raw)
    try:
        yaml_mod: Any = importlib.import_module("yaml")
        return yaml_mod.safe_load(raw)
    except ModuleNotFoundError:
        try:
            return json.loads(raw)
        except json.JSONDecodeError as exc:
            raise RuntimeError(
                f"PyYAML is required to load YAML file {path}; install pyyaml or use JSON"
            ) from exc


def normalize_vendor(value: str) -> str:
    cleaned = value.strip().lower()
    return VENDOR_ALIASES.get(cleaned, cleaned)


def validate_suite_dict(suite: Any, schema_path: Path = EVAL_SUITE_SCHEMA_PATH) -> list[str]:
    """Validate an eval suite dict against schemas/eval-suite.schema.json.

    Uses jsonschema when installed, plus structural checks that always run.
    """
    errors: list[str] = []
    if not isinstance(suite, dict):
        return ["suite root must be an object/mapping"]

    try:
        jsonschema_mod: Any = importlib.import_module("jsonschema")
        if schema_path.exists():
            schema = json.loads(schema_path.read_text(encoding="utf-8"))
            validator = jsonschema_mod.Draft202012Validator(schema)
            for err in sorted(validator.iter_errors(suite), key=lambda e: list(e.path)):
                loc = ".".join(str(p) for p in err.path) or "<root>"
                errors.append(f"{loc}: {err.message}")
    except ModuleNotFoundError:
        pass

    # Deterministic structural checks independent of optional jsonschema package
    if suite.get("schema_version") != SCHEMA_VERSION:
        errors.append(f"schema_version must equal {SCHEMA_VERSION!r}")
    suite_type = suite.get("suite_type")
    if suite_type not in SUITE_TYPES:
        errors.append(f"suite_type must be one of {SUITE_TYPES}")
    mode = suite.get("evidence_mode", "hermetic")
    if mode not in EVIDENCE_MODES:
        errors.append(f"evidence_mode must be one of {EVIDENCE_MODES}")

    cases = suite.get("cases")
    if not isinstance(cases, list) or not cases:
        errors.append("cases must be a non-empty list")
        return sorted(set(errors))

    seen_ids: set[str] = set()
    for idx, case in enumerate(cases):
        if not isinstance(case, dict):
            errors.append(f"cases[{idx}] must be an object")
            continue
        cid = case.get("id")
        if not isinstance(cid, str) or not cid.strip():
            errors.append(f"cases[{idx}].id must be a non-empty string")
        elif cid in seen_ids:
            errors.append(f"duplicate case id: {cid}")
        else:
            seen_ids.add(cid)
        if not isinstance(case.get("prompt"), str) or not case["prompt"].strip():
            errors.append(f"cases[{idx}].prompt must be a non-empty string")
        if suite_type == "trigger":
            exp = case.get("expected_skills")
            if not isinstance(exp, list) or not exp:
                errors.append(
                    f"cases[{idx}] ({cid}): trigger suite cases require non-empty expected_skills"
                )
        graders = case.get("graders")
        if graders is not None:
            if not isinstance(graders, list):
                errors.append(f"cases[{idx}].graders must be a list")
            else:
                for g_idx, g in enumerate(graders):
                    if not isinstance(g, dict) or g.get("type") not in {
                        "command",
                        "file",
                        "trajectory",
                        "llm_rubric",
                    }:
                        errors.append(f"cases[{idx}].graders[{g_idx}]: invalid grader type")
    return sorted(set(errors))


# ---------------------------------------------------------------------------
# Trace parsing (ATIF-v1.8 JSON and Claude/Codex/OpenCode JSONL)
# ---------------------------------------------------------------------------


@dataclass
class NormalizedToolCall:
    name: str
    arguments: dict[str, Any]
    signature: str
    errored: bool
    exit_code: int | None
    command_text: str | None


@dataclass
class NormalizedTrace:
    format: str
    session_id: str
    model_name: str
    outcome: str
    step_count: int
    tool_calls: list[NormalizedToolCall]
    assistant_messages: list[str]
    prompt_tokens: int | None
    completion_tokens: int | None


def _canonical_signature(name: str, args: dict[str, Any]) -> str:
    try:
        encoded = json.dumps(args, sort_keys=True, separators=(",", ":"))
    except TypeError:
        encoded = str(args)
    return f"{name}:{encoded}"


def _extract_exit_code(text: str) -> int | None:
    m = re.search(r"(?:exit(?:ed)?\s+(?:with\s+)?(?:code|status)[:\s=]+)(\d+)", text, re.IGNORECASE)
    if m:
        return int(m.group(1))
    return None


def _extract_command_text(name: str, args: dict[str, Any]) -> str | None:
    for key in ("command", "cmd", "CommandLine", "script"):
        val = args.get(key)
        if isinstance(val, str) and val.strip():
            return val.strip()
    if name.lower() in {"bash", "shell", "run_command", "exec", "terminal"}:
        for val in args.values():
            if isinstance(val, str) and val.strip():
                return val.strip()
    return None


def parse_trace_file(path: Path) -> NormalizedTrace:
    """Parse either an ATIF-v1.8 JSON file or a JSONL agent transcript."""
    raw = path.read_text(encoding="utf-8").strip()
    if not raw:
        raise ValueError(f"trace file is empty: {path}")

    # Try full JSON object first (ATIF-v1.8 or JSON transcript array/dict)
    try:
        parsed = json.loads(raw)
    except json.JSONDecodeError:
        parsed = None

    if isinstance(parsed, dict) and str(parsed.get("schema_version", "")).startswith("ATIF"):
        return _parse_atif(parsed)

    if isinstance(parsed, list):
        events = [e for e in parsed if isinstance(e, dict)]
        return _parse_jsonl_events(events)

    if isinstance(parsed, dict) and isinstance(parsed.get("events"), list):
        events = [e for e in parsed["events"] if isinstance(e, dict)]
        return _parse_jsonl_events(events)

    # Fall back to JSONL line-by-line
    events = []
    for line in raw.splitlines():
        line = line.strip()
        if not line:
            continue
        obj = json.loads(line)
        if isinstance(obj, dict):
            events.append(obj)
    if not events:
        raise ValueError(f"no valid JSON/JSONL events found in {path}")
    return _parse_jsonl_events(events)


def _parse_atif(doc: dict[str, Any]) -> NormalizedTrace:
    agent = doc.get("agent") if isinstance(doc.get("agent"), dict) else {}
    extra = doc.get("extra") if isinstance(doc.get("extra"), dict) else {}
    metrics = doc.get("final_metrics") if isinstance(doc.get("final_metrics"), dict) else {}
    steps = doc.get("steps") if isinstance(doc.get("steps"), list) else []

    tool_calls: list[NormalizedToolCall] = []
    assistant_messages: list[str] = []

    for step in steps:
        if not isinstance(step, dict):
            continue
        source = str(step.get("source", "")).lower()
        msg = step.get("message")
        if isinstance(msg, str) and msg.strip() and source in {"agent", "assistant"}:
            assistant_messages.append(msg)

        obs_by_id: dict[str, str] = {}
        obs = step.get("observation")
        if isinstance(obs, dict) and isinstance(obs.get("results"), list):
            for res in obs["results"]:
                if isinstance(res, dict):
                    cid = str(res.get("source_call_id", ""))
                    obs_by_id[cid] = str(res.get("content", ""))

        calls = step.get("tool_calls")
        if isinstance(calls, list):
            for call in calls:
                if not isinstance(call, dict):
                    continue
                fname = str(call.get("function_name", "")).strip()
                args = call.get("arguments")
                if not isinstance(args, dict):
                    args = {}
                call_id = str(call.get("tool_call_id", ""))
                obs_content = obs_by_id.get(call_id, "")
                exit_code = _extract_exit_code(obs_content)
                errored = (exit_code is not None and exit_code != 0) or bool(
                    TOOL_ERROR_RE.search(obs_content)
                )
                tool_calls.append(
                    NormalizedToolCall(
                        name=fname,
                        arguments=args,
                        signature=_canonical_signature(fname, args),
                        errored=errored,
                        exit_code=exit_code,
                        command_text=_extract_command_text(fname, args),
                    )
                )

    prompt_tokens = (
        int(metrics["total_prompt_tokens"])
        if isinstance(metrics.get("total_prompt_tokens"), int)
        else None
    )
    completion_tokens = (
        int(metrics["total_completion_tokens"])
        if isinstance(metrics.get("total_completion_tokens"), int)
        else None
    )

    return NormalizedTrace(
        format=str(doc.get("schema_version", "ATIF-v1.8")),
        session_id=str(doc.get("session_id", "")),
        model_name=str(agent.get("model_name", "")),
        outcome=str(extra.get("outcome", "unknown")),
        step_count=len(steps),
        tool_calls=tool_calls,
        assistant_messages=assistant_messages,
        prompt_tokens=prompt_tokens,
        completion_tokens=completion_tokens,
    )


def _parse_jsonl_events(events: list[dict[str, Any]]) -> NormalizedTrace:
    tool_calls: list[NormalizedToolCall] = []
    assistant_messages: list[str] = []
    results_by_id: dict[str, tuple[bool, int | None, str]] = {}
    pending_calls: list[tuple[str, str, dict[str, Any]]] = []
    prompt_tokens = 0
    completion_tokens = 0
    tokens_seen = False
    outcome = "completed"
    model_name = ""
    session_id = ""

    for ev in events:
        if not session_id and isinstance(ev.get("session_id"), str):
            session_id = ev["session_id"]
        if not model_name and isinstance(ev.get("model"), str):
            model_name = ev["model"]
        if ev.get("outcome") in {"completed", "failed", "cancelled"}:
            outcome = str(ev["outcome"])
        if ev.get("is_error") is True and ev.get("type") == "result":
            outcome = "failed"

        usage = ev.get("usage")
        if isinstance(usage, dict):
            if isinstance(usage.get("input_tokens"), int):
                prompt_tokens += usage["input_tokens"]
                tokens_seen = True
            if isinstance(usage.get("output_tokens"), int):
                completion_tokens += usage["output_tokens"]
                tokens_seen = True

        # Top-level tool_call / tool_result events
        ev_type = str(ev.get("type", "")).lower()
        if ev_type in {"tool_use", "tool_call"}:
            cid = str(ev.get("id", f"call-{len(pending_calls)}"))
            name = str(ev.get("name", ev.get("tool", ""))).strip()
            args = ev.get("input") or ev.get("arguments") or {}
            if not isinstance(args, dict):
                args = {}
            pending_calls.append((cid, name, args))
        elif ev_type == "tool_result":
            cid = str(ev.get("tool_use_id", ev.get("id", "")))
            content = str(ev.get("content", ev.get("output", "")))
            ec = ev.get("exit_code")
            exit_code = int(ec) if isinstance(ec, int) else _extract_exit_code(content)
            errored = (
                bool(ev.get("is_error"))
                or (exit_code is not None and exit_code != 0)
                or bool(TOOL_ERROR_RE.search(content))
            )
            results_by_id[cid] = (errored, exit_code, content)

        # Nested Claude stream-json message.content blocks
        msg = ev.get("message")
        if isinstance(msg, dict):
            if not model_name and isinstance(msg.get("model"), str):
                model_name = msg["model"]
            content_blocks = msg.get("content")
            if isinstance(content_blocks, list):
                for block in content_blocks:
                    if not isinstance(block, dict):
                        continue
                    btype = block.get("type")
                    if btype == "text" and isinstance(block.get("text"), str):
                        assistant_messages.append(block["text"])
                    elif btype == "tool_use":
                        cid = str(block.get("id", f"call-{len(pending_calls)}"))
                        name = str(block.get("name", "")).strip()
                        args = block.get("input")
                        if not isinstance(args, dict):
                            args = {}
                        pending_calls.append((cid, name, args))
                    elif btype == "tool_result":
                        cid = str(block.get("tool_use_id", ""))
                        text = str(block.get("content", ""))
                        exit_code = _extract_exit_code(text)
                        errored = (
                            bool(block.get("is_error"))
                            or (exit_code is not None and exit_code != 0)
                            or bool(TOOL_ERROR_RE.search(text))
                        )
                        results_by_id[cid] = (errored, exit_code, text)
        elif isinstance(ev.get("text"), str) and ev_type in {"assistant", "message", "result"}:
            assistant_messages.append(ev["text"])
        elif isinstance(ev.get("result"), str) and ev_type == "result":
            assistant_messages.append(ev["result"])

    for cid, name, args in pending_calls:
        errored, exit_code, _ = results_by_id.get(cid, (False, None, ""))
        tool_calls.append(
            NormalizedToolCall(
                name=name,
                arguments=args,
                signature=_canonical_signature(name, args),
                errored=errored,
                exit_code=exit_code,
                command_text=_extract_command_text(name, args),
            )
        )

    return NormalizedTrace(
        format="jsonl",
        session_id=session_id,
        model_name=model_name,
        outcome=outcome,
        step_count=len(events),
        tool_calls=tool_calls,
        assistant_messages=assistant_messages,
        prompt_tokens=prompt_tokens if tokens_seen else None,
        completion_tokens=completion_tokens if tokens_seen else None,
    )


# ---------------------------------------------------------------------------
# Graders
# ---------------------------------------------------------------------------


def _max_consecutive_repeats(signatures: list[str]) -> int:
    best = 0
    cur = 0
    prev: str | None = None
    for sig in signatures:
        if sig == prev:
            cur += 1
        else:
            prev = sig
            cur = 1
        if cur > best:
            best = cur
    return best


def _is_subsequence(needle: list[str], haystack: list[str]) -> bool:
    it = iter(haystack)
    return all(item in it for item in needle)


def grade_trajectory(grader: dict[str, Any], trace: NormalizedTrace) -> dict[str, Any]:
    failures: list[str] = []
    tool_names = [c.name for c in trace.tool_calls]
    tool_errors = sum(1 for c in trace.tool_calls if c.errored)
    max_repeat = _max_consecutive_repeats([c.signature for c in trace.tool_calls])

    if grader.get("require_completed") and trace.outcome != "completed":
        failures.append(f"expected outcome 'completed', got {trace.outcome!r}")

    for req in grader.get("required_tools", []):
        if req not in tool_names:
            failures.append(f"required tool missing: {req}")

    for forb in grader.get("forbidden_tools", []):
        if forb in tool_names:
            failures.append(f"forbidden tool invoked: {forb}")

    ordered = grader.get("ordered_tools", [])
    if ordered and not _is_subsequence(ordered, tool_names):
        failures.append(
            f"ordered tool sequence {ordered} not satisfied by observed sequence {tool_names}"
        )

    max_steps = grader.get("max_steps")
    if isinstance(max_steps, int) and trace.step_count > max_steps:
        failures.append(f"step count {trace.step_count} exceeds max_steps {max_steps}")

    max_tool_errors = grader.get("max_tool_errors")
    if isinstance(max_tool_errors, int) and tool_errors > max_tool_errors:
        failures.append(f"tool error count {tool_errors} exceeds max_tool_errors {max_tool_errors}")

    max_repeat_allowed = grader.get("max_repeat_tool_calls")
    if isinstance(max_repeat_allowed, int) and max_repeat > max_repeat_allowed:
        failures.append(
            f"consecutive identical tool calls {max_repeat} exceeds max_repeat_tool_calls {max_repeat_allowed} (thrashing)"
        )

    if grader.get("require_verified_claims"):
        claimed_pass = any(PASS_CLAIM_RE.search(m) for m in trace.assistant_messages)
        if claimed_pass:
            verified_test_pass = any(
                c.command_text is not None
                and bool(TEST_CMD_RE.search(c.command_text))
                and not c.errored
                and (c.exit_code is None or c.exit_code == 0)
                for c in trace.tool_calls
            )
            if not verified_test_pass:
                failures.append(
                    "assistant claimed passing tests without a matching verified passing test command in trace"
                )

    max_prompt = grader.get("max_prompt_tokens")
    if isinstance(max_prompt, int):
        if trace.prompt_tokens is None:
            failures.append("max_prompt_tokens configured but trace reported no prompt token usage")
        elif trace.prompt_tokens > max_prompt:
            failures.append(
                f"prompt tokens {trace.prompt_tokens} exceeds max_prompt_tokens {max_prompt}"
            )

    max_comp = grader.get("max_completion_tokens")
    if isinstance(max_comp, int):
        if trace.completion_tokens is None:
            failures.append(
                "max_completion_tokens configured but trace reported no completion token usage"
            )
        elif trace.completion_tokens > max_comp:
            failures.append(
                f"completion tokens {trace.completion_tokens} exceeds max_completion_tokens {max_comp}"
            )

    return {
        "type": "trajectory",
        "name": grader.get("name", "trajectory"),
        "passed": len(failures) == 0,
        "failures": failures,
        "metrics": {
            "format": trace.format,
            "outcome": trace.outcome,
            "step_count": trace.step_count,
            "tool_call_count": len(trace.tool_calls),
            "tool_sequence": tool_names,
            "tool_errors": tool_errors,
            "max_consecutive_repeat_calls": max_repeat,
            "prompt_tokens": trace.prompt_tokens,
            "completion_tokens": trace.completion_tokens,
        },
    }


def grade_file(grader: dict[str, Any], workdir: Path) -> dict[str, Any]:
    target = workdir / grader["path"]
    failures: list[str] = []
    exists = target.exists()

    if "exists" in grader and bool(grader["exists"]) != exists:
        failures.append(f"file {grader['path']}: expected exists={grader['exists']}, got {exists}")

    if exists and target.is_file():
        content = target.read_text(encoding="utf-8", errors="replace")
        if "contains" in grader and grader["contains"] not in content:
            failures.append(f"file {grader['path']} missing expected substring")
        if "not_contains" in grader and grader["not_contains"] in content:
            failures.append(f"file {grader['path']} contains forbidden substring")
        if "regex" in grader and not re.search(grader["regex"], content, re.MULTILINE):
            failures.append(f"file {grader['path']} did not match regex {grader['regex']!r}")
    elif any(k in grader for k in ("contains", "not_contains", "regex")):
        failures.append(f"file {grader['path']} does not exist for content assertion")

    return {
        "type": "file",
        "name": grader.get("name", f"file:{grader['path']}"),
        "passed": len(failures) == 0,
        "failures": failures,
    }


def grade_command(grader: dict[str, Any], workdir: Path, run_commands: bool) -> dict[str, Any]:
    if not run_commands:
        return {
            "type": "command",
            "name": grader.get("name", grader["command"]),
            "passed": True,
            "skipped": True,
            "failures": [],
            "note": "command grader skipped (pass --run-commands to execute shell commands)",
        }

    timeout = int(grader.get("timeout_seconds", 120))
    expected_code = int(grader.get("expected_exit_code", 0))
    proc = subprocess.run(
        grader["command"],
        shell=True,
        cwd=str(workdir),
        capture_output=True,
        text=True,
        timeout=timeout,
    )
    failures: list[str] = []
    if proc.returncode != expected_code:
        failures.append(f"exit code {proc.returncode} != expected {expected_code}")
    if "stdout_contains" in grader and grader["stdout_contains"] not in proc.stdout:
        failures.append("stdout missing expected substring")
    if "stdout_regex" in grader and not re.search(
        grader["stdout_regex"], proc.stdout, re.MULTILINE
    ):
        failures.append(f"stdout did not match regex {grader['stdout_regex']!r}")

    return {
        "type": "command",
        "name": grader.get("name", grader["command"]),
        "passed": len(failures) == 0,
        "exit_code": proc.returncode,
        "failures": failures,
    }


def check_llm_rubric_policy(grader: dict[str, Any], candidate_vendor: str | None) -> dict[str, Any]:
    failures: list[str] = []
    judge_vendor = normalize_vendor(str(grader.get("judge_vendor", "")))
    require_cross = bool(grader.get("require_cross_vendor", True))
    if require_cross and candidate_vendor:
        if normalize_vendor(candidate_vendor) == judge_vendor:
            failures.append(
                f"cross-vendor judge violation: judge_vendor={judge_vendor!r} matches candidate_vendor={candidate_vendor!r}"
            )
    return {
        "type": "llm_rubric",
        "name": grader.get("name", "llm_rubric"),
        "passed": len(failures) == 0,
        "skipped": len(failures) == 0,
        "failures": failures,
        "note": "rubric policy verified; execute blinded LLM judging via scripts/run-blinded-eval.py",
    }


# ---------------------------------------------------------------------------
# Skill Trigger Eval (progressive-disclosure routing precision / recall / F1)
# ---------------------------------------------------------------------------


def _parse_frontmatter(path: Path) -> dict[str, Any]:
    text = path.read_text(encoding="utf-8", errors="replace")
    if not text.startswith("---"):
        return {}
    end = text.find("\n---", 3)
    if end == -1:
        return {}
    block = text[3:end]
    try:
        yaml_mod: Any = importlib.import_module("yaml")
        data = yaml_mod.safe_load(block)
        return data if isinstance(data, dict) else {}
    except ModuleNotFoundError:
        result: dict[str, Any] = {}
        current_list_key: str | None = None
        for line in block.splitlines():
            stripped = line.strip()
            if not stripped or stripped.startswith("#"):
                continue
            if stripped.startswith("- ") and current_list_key:
                result.setdefault(current_list_key, []).append(stripped[2:].strip().strip("\"'"))
                continue
            if ":" in line and not line.startswith("  "):
                key, _, val = line.partition(":")
                key = key.strip()
                val = val.strip().strip("\"'")
                if val:
                    result[key] = val
                    current_list_key = None
                else:
                    result[key] = []
                    current_list_key = key
        return result


def _tokenize(text: str) -> list[str]:
    tokens = re.findall(r"[a-z0-9][a-z0-9+@^-]*", text.lower())
    return [t for t in tokens if len(t) > 1 and t not in STOPWORDS]


def load_skill_index(skills_dir: Path) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    for skill_md in sorted(skills_dir.rglob("SKILL.md")):
        rel = skill_md.relative_to(skills_dir).parent.as_posix()
        fm = _parse_frontmatter(skill_md)
        name = str(fm.get("name", rel.split("/")[-1]))
        desc = str(fm.get("description", ""))
        triggers = fm.get("triggers") if isinstance(fm.get("triggers"), list) else []
        meta = fm.get("metadata") if isinstance(fm.get("metadata"), dict) else {}
        tags = meta.get("tags") if isinstance(meta.get("tags"), list) else []
        records.append(
            {
                "id": rel,
                "name": name,
                "description": desc,
                "triggers": [str(t).lower().strip() for t in triggers if str(t).strip()],
                "tags": [str(t).lower().strip() for t in tags if str(t).strip()],
                "tokens": Counter(
                    _tokenize(
                        f"{name} {rel.replace('/', ' ')} {desc} {' '.join(map(str, triggers))} {' '.join(map(str, tags))}"
                    )
                ),
            }
        )
    return records


def rank_skills_for_prompt(
    prompt: str, skills: list[dict[str, Any]], top_k: int = 3
) -> list[tuple[str, float]]:
    prompt_lower = prompt.lower()
    prompt_tokens = _tokenize(prompt)
    prompt_set = set(prompt_tokens)
    num_docs = max(len(skills), 1)

    df: Counter[str] = Counter()
    for s in skills:
        for tok in s["tokens"]:
            df[tok] += 1

    scored: list[tuple[str, float]] = []
    for s in skills:
        score = 0.0
        # Exact trigger phrase match carries strongest progressive-disclosure signal
        for trig in s["triggers"]:
            if len(trig) >= 3 and re.search(
                rf"(?<![a-z0-9]){re.escape(trig)}(?![a-z0-9])", prompt_lower
            ):
                score += 6.0 + 0.5 * len(trig.split())
        # Direct skill name match
        name_l = s["name"].lower()
        if len(name_l) >= 3 and re.search(
            rf"(?<![a-z0-9]){re.escape(name_l)}(?![a-z0-9])", prompt_lower
        ):
            score += 4.0
        # IDF-weighted token overlap across description, triggers, and tags
        doc_len = max(sum(s["tokens"].values()), 1)
        for tok in prompt_set:
            tf = s["tokens"].get(tok, 0)
            if tf > 0:
                idf = math.log((num_docs + 1.0) / (df[tok] + 1.0)) + 1.0
                score += (tf / (tf + 0.5 + 0.05 * doc_len)) * idf
        if score > 0.0:
            scored.append((s["id"], round(score, 4)))

    scored.sort(key=lambda pair: (-pair[1], pair[0]))
    return scored[:top_k]


def run_trigger_eval(suite: dict[str, Any], skills_dir: Path) -> dict[str, Any]:
    skills = load_skill_index(skills_dir)
    if not skills:
        raise ValueError(f"no SKILL.md files discovered under {skills_dir}")

    tp = 0
    fp = 0
    fn = 0
    case_reports: list[dict[str, Any]] = []
    confusion_pairs: list[dict[str, Any]] = []

    for case in suite["cases"]:
        top_k = int(case.get("top_k", 3))
        ranked = rank_skills_for_prompt(case["prompt"], skills, top_k=top_k)
        matched_ids = [sid for sid, _ in ranked]
        expected = list(case.get("expected_skills", []))
        forbidden = list(case.get("forbidden_skills", []))

        hits = [s for s in expected if s in matched_ids]
        misses = [s for s in expected if s not in matched_ids]
        forbidden_hits = [s for s in forbidden if s in matched_ids]

        # Count TP for expected hits, FN for misses, FP for forbidden triggers hit
        tp += len(hits)
        fn += len(misses)
        fp += len(forbidden_hits)

        for fh in forbidden_hits:
            confusion_pairs.append(
                {
                    "case_id": case["id"],
                    "expected": expected,
                    "confused_with": fh,
                }
            )

        case_reports.append(
            {
                "case_id": case["id"],
                "passed": len(misses) == 0 and len(forbidden_hits) == 0,
                "expected_skills": expected,
                "forbidden_skills": forbidden,
                "top_matches": [{"skill": sid, "score": sc} for sid, sc in ranked],
                "misses": misses,
                "forbidden_hits": forbidden_hits,
            }
        )

    precision = tp / (tp + fp) if (tp + fp) > 0 else 1.0
    recall = tp / (tp + fn) if (tp + fn) > 0 else 0.0
    f1 = (2 * precision * recall / (precision + recall)) if (precision + recall) > 0 else 0.0

    thresholds = suite.get("thresholds") or {}
    gate_failures: list[str] = []
    if "precision_min" in thresholds and precision < float(thresholds["precision_min"]):
        gate_failures.append(
            f"precision {precision:.4f} < precision_min {thresholds['precision_min']}"
        )
    if "recall_min" in thresholds and recall < float(thresholds["recall_min"]):
        gate_failures.append(f"recall {recall:.4f} < recall_min {thresholds['recall_min']}")
    if "f1_min" in thresholds and f1 < float(thresholds["f1_min"]):
        gate_failures.append(f"f1 {f1:.4f} < f1_min {thresholds['f1_min']}")

    return {
        "suite_id": suite["suite_id"],
        "suite_type": suite["suite_type"],
        "skills_indexed": len(skills),
        "cases_total": len(case_reports),
        "cases_passed": sum(1 for c in case_reports if c["passed"]),
        "metrics": {
            "tp": tp,
            "fp": fp,
            "fn": fn,
            "precision": round(precision, 4),
            "recall": round(recall, 4),
            "f1": round(f1, 4),
        },
        "confusion_pairs": confusion_pairs,
        "gate_passed": len(gate_failures) == 0,
        "gate_failures": gate_failures,
        "cases": case_reports,
    }


# ---------------------------------------------------------------------------
# pass@k and pass^k math + promotion & baseline regression comparison
# ---------------------------------------------------------------------------


def unbiased_pass_at_k(n: int, c: int, k: int) -> float:
    """Exact unbiased estimator: 1 - C(n - c, k) / C(n, k)."""
    if n <= 0 or k <= 0:
        raise ValueError("n and k must be positive integers")
    if c < 0 or c > n:
        raise ValueError("c must satisfy 0 <= c <= n")
    effective_k = min(k, n)
    if n - c < effective_k:
        return 1.0
    return 1.0 - (math.comb(n - c, effective_k) / math.comb(n, effective_k))


def pass_pow_k(n: int, c: int, k: int) -> float:
    """Consistency metric: probability that all k independent trials succeed = (c/n)^k."""
    if n <= 0 or k <= 0:
        raise ValueError("n and k must be positive integers")
    if c < 0 or c > n:
        raise ValueError("c must satisfy 0 <= c <= n")
    return (c / n) ** k


def score_results(
    results_payload: Any,
    k: int,
    suite: dict[str, Any] | None = None,
    promote_threshold: float | None = None,
) -> dict[str, Any]:
    """Aggregate per-case trial outcomes into pass@k, pass^k, and CI gate verdict.

    Accepts either:
      - {"trials": [{"case_id": "...", "passed": true}, ...]}
      - [{"case_id": "...", "passed": true}, ...]
    """
    trials = results_payload["trials"] if isinstance(results_payload, dict) else results_payload
    if not isinstance(trials, list) or not trials:
        raise ValueError("results payload must contain a non-empty list of trial outcomes")

    grouped: dict[str, list[bool]] = {}
    for entry in trials:
        if not isinstance(entry, dict) or "case_id" not in entry or "passed" not in entry:
            raise ValueError("each trial outcome must be an object with 'case_id' and 'passed'")
        grouped.setdefault(str(entry["case_id"]), []).append(bool(entry["passed"]))

    thresholds = (suite.get("thresholds") if isinstance(suite, dict) else None) or {}
    suite_type = (
        suite.get("suite_type") if isinstance(suite, dict) else "regression"
    ) or "regression"
    promo_min = (
        promote_threshold
        if promote_threshold is not None
        else float(thresholds.get("promote_pass_pow_k", 0.90))
    )

    case_scores: list[dict[str, Any]] = []
    for cid in sorted(grouped):
        outcomes = grouped[cid]
        n = len(outcomes)
        c = sum(1 for x in outcomes if x)
        pak = unbiased_pass_at_k(n, c, k)
        ppk = pass_pow_k(n, c, k)
        ready_to_promote = suite_type == "capability" and n >= k and ppk >= promo_min
        case_scores.append(
            {
                "case_id": cid,
                "trials": n,
                "passes": c,
                "raw_pass_rate": round(c / n, 4),
                "k": k,
                "pass_at_k": round(pak, 4),
                "pass_pow_k": round(ppk, 4),
                "ready_for_regression_promotion": ready_to_promote,
            }
        )

    avg_pass_at_k = sum(cs["pass_at_k"] for cs in case_scores) / len(case_scores)
    avg_pass_pow_k = sum(cs["pass_pow_k"] for cs in case_scores) / len(case_scores)

    gate_failures: list[str] = []
    if "pass_at_k_min" in thresholds and avg_pass_at_k < float(thresholds["pass_at_k_min"]):
        gate_failures.append(
            f"mean pass@{k} {avg_pass_at_k:.4f} < pass_at_k_min {thresholds['pass_at_k_min']}"
        )
    if "pass_pow_k_min" in thresholds and avg_pass_pow_k < float(thresholds["pass_pow_k_min"]):
        gate_failures.append(
            f"mean pass^{k} {avg_pass_pow_k:.4f} < pass_pow_k_min {thresholds['pass_pow_k_min']}"
        )

    return {
        "suite_id": suite["suite_id"] if isinstance(suite, dict) else "ad-hoc",
        "suite_type": suite_type,
        "k": k,
        "cases_total": len(case_scores),
        "mean_pass_at_k": round(avg_pass_at_k, 4),
        "mean_pass_pow_k": round(avg_pass_pow_k, 4),
        "promotion_candidates": [
            cs["case_id"] for cs in case_scores if cs["ready_for_regression_promotion"]
        ],
        "gate_passed": len(gate_failures) == 0,
        "gate_failures": gate_failures,
        "cases": case_scores,
    }


def compare_scorecards(
    baseline: dict[str, Any], candidate: dict[str, Any], tolerance: float = 0.0
) -> dict[str, Any]:
    base_map = {c["case_id"]: c for c in baseline.get("cases", [])}
    cand_map = {c["case_id"]: c for c in candidate.get("cases", [])}

    regressions: list[dict[str, Any]] = []
    improvements: list[dict[str, Any]] = []
    for cid in sorted(set(base_map) | set(cand_map)):
        if cid not in base_map or cid not in cand_map:
            continue
        b = base_map[cid]
        c = cand_map[cid]
        delta_pow = round(float(c["pass_pow_k"]) - float(b["pass_pow_k"]), 4)
        delta_at = round(float(c["pass_at_k"]) - float(b["pass_at_k"]), 4)
        if delta_pow < -tolerance or delta_at < -tolerance:
            regressions.append(
                {
                    "case_id": cid,
                    "baseline_pass_pow_k": b["pass_pow_k"],
                    "candidate_pass_pow_k": c["pass_pow_k"],
                    "delta_pass_pow_k": delta_pow,
                    "delta_pass_at_k": delta_at,
                }
            )
        elif delta_pow > tolerance or delta_at > tolerance:
            improvements.append(
                {
                    "case_id": cid,
                    "baseline_pass_pow_k": b["pass_pow_k"],
                    "candidate_pass_pow_k": c["pass_pow_k"],
                    "delta_pass_pow_k": delta_pow,
                    "delta_pass_at_k": delta_at,
                }
            )

    return {
        "baseline_mean_pass_pow_k": baseline.get("mean_pass_pow_k"),
        "candidate_mean_pass_pow_k": candidate.get("mean_pass_pow_k"),
        "delta_mean_pass_pow_k": round(
            float(candidate.get("mean_pass_pow_k", 0.0))
            - float(baseline.get("mean_pass_pow_k", 0.0)),
            4,
        ),
        "regressions": regressions,
        "improvements": improvements,
        "passed": len(regressions) == 0,
    }


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------


def _emit(payload: dict[str, Any], output_path: str | None) -> None:
    rendered = json.dumps(payload, indent=2, sort_keys=False)
    if output_path:
        out = Path(output_path)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(rendered + "\n", encoding="utf-8")
    print(rendered)


def cmd_validate(args: argparse.Namespace) -> int:
    suite = load_structured_file(Path(args.suite))
    errors = validate_suite_dict(suite)
    report = {
        "suite": args.suite,
        "valid": len(errors) == 0,
        "errors": errors,
    }
    _emit(report, args.output)
    return 0 if report["valid"] else 1


def cmd_grade_trace(args: argparse.Namespace) -> int:
    suite = load_structured_file(Path(args.suite))
    errors = validate_suite_dict(suite)
    if errors:
        _emit({"valid": False, "errors": errors}, args.output)
        return 2

    cases = [c for c in suite["cases"] if c["id"] == args.case]
    if not cases:
        raise SystemExit(f"case {args.case!r} not found in suite {args.suite}")
    case = cases[0]

    trace = parse_trace_file(Path(args.trace))
    workdir = Path(args.workdir).resolve() if args.workdir else Path.cwd()

    grader_results: list[dict[str, Any]] = []
    for grader in case.get("graders", []):
        gtype = grader["type"]
        if gtype == "trajectory":
            grader_results.append(grade_trajectory(grader, trace))
        elif gtype == "file":
            grader_results.append(grade_file(grader, workdir))
        elif gtype == "command":
            grader_results.append(grade_command(grader, workdir, args.run_commands))
        elif gtype == "llm_rubric":
            grader_results.append(check_llm_rubric_policy(grader, args.candidate_vendor))

    passed = all(r["passed"] for r in grader_results)
    report = {
        "suite_id": suite["suite_id"],
        "case_id": case["id"],
        "trace": args.trace,
        "passed": passed,
        "graders": grader_results,
    }
    _emit(report, args.output)
    return 0 if passed else 1


def cmd_trigger_eval(args: argparse.Namespace) -> int:
    suite = load_structured_file(Path(args.suite))
    errors = validate_suite_dict(suite)
    if errors:
        _emit({"valid": False, "errors": errors}, args.output)
        return 2
    report = run_trigger_eval(suite, Path(args.skills_dir))
    _emit(report, args.output)
    return 0 if report["gate_passed"] else 1


def cmd_score(args: argparse.Namespace) -> int:
    suite = load_structured_file(Path(args.suite)) if args.suite else None
    if suite is not None:
        errors = validate_suite_dict(suite)
        if errors:
            _emit({"valid": False, "errors": errors}, args.output)
            return 2
    results = load_structured_file(Path(args.results))
    k = args.k or (int(suite.get("trials", 1)) if isinstance(suite, dict) else 1)
    report = score_results(
        results,
        k=k,
        suite=suite,
        promote_threshold=args.promote_threshold,
    )
    _emit(report, args.output)
    return 0 if report["gate_passed"] else 1


def cmd_compare(args: argparse.Namespace) -> int:
    baseline = load_structured_file(Path(args.baseline))
    candidate = load_structured_file(Path(args.candidate))
    report = compare_scorecards(baseline, candidate, tolerance=args.tolerance)
    _emit(report, args.output)
    return 0 if report["passed"] else 1


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="eval-runner",
        description="Portable Agent Evals runner (Agent Toolkit + Veasel ATIF-v1.8)",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_val = sub.add_parser("validate", help="Validate an eval suite manifest")
    p_val.add_argument("--suite", required=True)
    p_val.add_argument("--output")
    p_val.set_defaults(func=cmd_validate)

    p_grade = sub.add_parser("grade-trace", help="Grade an ATIF-v1.8 or JSONL trace")
    p_grade.add_argument("--suite", required=True)
    p_grade.add_argument("--case", required=True)
    p_grade.add_argument("--trace", required=True)
    p_grade.add_argument("--workdir")
    p_grade.add_argument("--run-commands", action="store_true")
    p_grade.add_argument("--candidate-vendor")
    p_grade.add_argument("--output")
    p_grade.set_defaults(func=cmd_grade_trace)

    p_trig = sub.add_parser("trigger-eval", help="Evaluate progressive-disclosure skill routing")
    p_trig.add_argument("--suite", required=True)
    p_trig.add_argument("--skills-dir", default=str(REPO_ROOT / "skills"))
    p_trig.add_argument("--output")
    p_trig.set_defaults(func=cmd_trigger_eval)

    p_score = sub.add_parser("score", help="Compute unbiased pass@k and pass^k metrics")
    p_score.add_argument("--results", required=True)
    p_score.add_argument("--suite")
    p_score.add_argument("--k", type=int)
    p_score.add_argument("--promote-threshold", type=float)
    p_score.add_argument("--output")
    p_score.set_defaults(func=cmd_score)

    p_cmp = sub.add_parser("compare", help="Detect regressions between baseline and candidate")
    p_cmp.add_argument("--baseline", required=True)
    p_cmp.add_argument("--candidate", required=True)
    p_cmp.add_argument("--tolerance", type=float, default=0.0)
    p_cmp.add_argument("--output")
    p_cmp.set_defaults(func=cmd_compare)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())
