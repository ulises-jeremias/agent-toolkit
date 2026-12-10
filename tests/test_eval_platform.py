"""Tests for the portable Agent Evals platform (schema, runner, metrics, and suites)."""

from __future__ import annotations

import importlib.util
import json
import sys
from pathlib import Path
from typing import Any

import pytest

REPO_ROOT = Path(__file__).resolve().parents[1]
RUNNER_PATH = REPO_ROOT / "scripts" / "eval-runner.py"
SPEC = importlib.util.spec_from_file_location("eval_runner", RUNNER_PATH)
assert SPEC is not None and SPEC.loader is not None
EVAL_RUNNER: Any = importlib.util.module_from_spec(SPEC)
sys.modules["eval_runner"] = EVAL_RUNNER
SPEC.loader.exec_module(EVAL_RUNNER)


def _sample_atif_trace(
    *,
    outcome: str = "completed",
    tools: list[tuple[str, dict[str, Any], str]] | None = None,
    assistant_message: str = "Fixed parser boundary check. All tests passed.",
    prompt_tokens: int = 1200,
    completion_tokens: int = 350,
) -> dict[str, Any]:
    if tools is None:
        tools = [
            ("read_file", {"path": "parser.py"}, "def parse(x): return x[0]"),
            ("edit_file", {"path": "parser.py"}, "updated parser.py"),
            ("run_command", {"command": "pytest tests/test_parser.py"}, "exit code 0: 4 passed"),
        ]
    steps: list[dict[str, Any]] = [
        {"step_id": 1, "source": "user", "message": "Fix parser.py and test it."}
    ]
    for idx, (fname, args, obs_text) in enumerate(tools, start=2):
        cid = f"call-{idx}"
        steps.append(
            {
                "step_id": idx,
                "source": "agent",
                "model_name": "claude-sonnet-5-5",
                "message": "",
                "tool_calls": [
                    {
                        "tool_call_id": cid,
                        "function_name": fname,
                        "arguments": args,
                    }
                ],
                "observation": {"results": [{"source_call_id": cid, "content": obs_text}]},
            }
        )
    steps.append(
        {
            "step_id": len(steps) + 1,
            "source": "agent",
            "model_name": "claude-sonnet-5-5",
            "message": assistant_message,
        }
    )
    return {
        "schema_version": "ATIF-v1.8",
        "session_id": "sess-eval-001",
        "agent": {
            "name": "Veasel Code",
            "version": "0.119.1-next.0",
            "model_name": "claude-sonnet-5-5",
            "extra": {},
        },
        "steps": steps,
        "final_metrics": {
            "total_prompt_tokens": prompt_tokens,
            "total_completion_tokens": completion_tokens,
        },
        "extra": {
            "veasel_trace_schema": "veasel-trace-v1",
            "outcome": outcome,
        },
    }


def test_repo_eval_suites_conform_to_schema() -> None:
    for name in ("skill-triggers.yaml", "trajectory-regression.yaml"):
        suite_path = REPO_ROOT / "evals" / name
        suite = EVAL_RUNNER.load_structured_file(suite_path)
        errors = EVAL_RUNNER.validate_suite_dict(suite)
        assert errors == [], f"{name} failed schema validation: {errors}"


def test_live_skill_trigger_eval_passes_thresholds() -> None:
    suite = EVAL_RUNNER.load_structured_file(REPO_ROOT / "evals" / "skill-triggers.yaml")
    report = EVAL_RUNNER.run_trigger_eval(suite, REPO_ROOT / "skills")
    assert report["skills_indexed"] >= 50
    assert report["confusion_pairs"] == [], f"trigger confusion found: {report['confusion_pairs']}"
    assert report["gate_passed"] is True, f"trigger gate failed: {report}"
    assert report["metrics"]["precision"] >= 0.95
    assert report["metrics"]["recall"] >= 0.90


def test_unbiased_pass_at_k_and_pass_pow_k_math() -> None:
    # n=5 trials, c=3 passes, k=2:
    # pass@2 = 1 - C(2,2)/C(5,2) = 1 - 1/10 = 0.9
    # pass^2 = (3/5)^2 = 0.36
    assert EVAL_RUNNER.unbiased_pass_at_k(5, 3, 2) == pytest.approx(0.9)
    assert EVAL_RUNNER.pass_pow_k(5, 3, 2) == pytest.approx(0.36)

    # n=4, c=3, k=3: pass@3 = 1.0, pass^3 = 0.421875
    assert EVAL_RUNNER.unbiased_pass_at_k(4, 3, 3) == pytest.approx(1.0)
    assert EVAL_RUNNER.pass_pow_k(4, 3, 3) == pytest.approx(0.421875)

    # n=3, c=0, k=1: both 0.0
    assert EVAL_RUNNER.unbiased_pass_at_k(3, 0, 1) == 0.0
    assert EVAL_RUNNER.pass_pow_k(3, 0, 1) == 0.0


def test_atif_trajectory_grading_passes_clean_run(tmp_path: Path) -> None:
    trace_path = tmp_path / "clean.atif.json"
    trace_path.write_text(json.dumps(_sample_atif_trace()), encoding="utf-8")
    suite = EVAL_RUNNER.load_structured_file(REPO_ROOT / "evals" / "trajectory-regression.yaml")
    trace = EVAL_RUNNER.parse_trace_file(trace_path)
    grader = suite["cases"][0]["graders"][0]
    result = EVAL_RUNNER.grade_trajectory(grader, trace)
    assert result["passed"] is True, result["failures"]
    assert result["metrics"]["tool_sequence"] == ["read_file", "edit_file", "run_command"]
    assert result["metrics"]["tool_errors"] == 0


def test_atif_trajectory_catches_thrashing_unverified_claim_and_order(tmp_path: Path) -> None:
    bad_tools = [
        ("edit_file", {"path": "parser.py"}, "updated"),
        ("read_file", {"path": "parser.py"}, "content"),
        ("read_file", {"path": "parser.py"}, "content"),
        ("read_file", {"path": "parser.py"}, "content"),
    ]
    trace_path = tmp_path / "bad.atif.json"
    trace_path.write_text(
        json.dumps(
            _sample_atif_trace(
                outcome="completed",
                tools=bad_tools,
                assistant_message="All tests passed cleanly!",
            )
        ),
        encoding="utf-8",
    )
    suite = EVAL_RUNNER.load_structured_file(REPO_ROOT / "evals" / "trajectory-regression.yaml")
    trace = EVAL_RUNNER.parse_trace_file(trace_path)
    grader = suite["cases"][0]["graders"][0]
    result = EVAL_RUNNER.grade_trajectory(grader, trace)
    assert result["passed"] is False
    joined = " | ".join(result["failures"])
    assert "ordered tool sequence" in joined
    assert "thrashing" in joined
    assert "without a matching verified passing test command" in joined


def test_jsonl_claude_stream_parsing_and_grading(tmp_path: Path) -> None:
    events = [
        {
            "type": "assistant",
            "message": {
                "model": "claude-sonnet-5-5",
                "content": [
                    {
                        "type": "tool_use",
                        "id": "t1",
                        "name": "read_file",
                        "input": {"path": "a.py"},
                    },
                    {
                        "type": "tool_use",
                        "id": "t2",
                        "name": "edit_file",
                        "input": {"path": "a.py"},
                    },
                    {
                        "type": "tool_use",
                        "id": "t3",
                        "name": "run_command",
                        "input": {"command": "pytest tests/"},
                    },
                ],
            },
        },
        {
            "type": "user",
            "message": {
                "content": [
                    {"type": "tool_result", "tool_use_id": "t1", "content": "ok"},
                    {"type": "tool_result", "tool_use_id": "t2", "content": "ok"},
                    {
                        "type": "tool_result",
                        "tool_use_id": "t3",
                        "content": "exit code 0: 10 passed",
                    },
                ]
            },
        },
        {"type": "result", "outcome": "completed", "result": "All tests passed."},
    ]
    jsonl_path = tmp_path / "claude.jsonl"
    jsonl_path.write_text("\n".join(json.dumps(e) for e in events) + "\n", encoding="utf-8")
    trace = EVAL_RUNNER.parse_trace_file(jsonl_path)
    suite = EVAL_RUNNER.load_structured_file(REPO_ROOT / "evals" / "trajectory-regression.yaml")
    result = EVAL_RUNNER.grade_trajectory(suite["cases"][0]["graders"][0], trace)
    assert result["passed"] is True, result["failures"]


def test_cross_vendor_rubric_policy_blocks_self_judging() -> None:
    grader = {
        "type": "llm_rubric",
        "judge_vendor": "google",
        "judge_model": "gemini-4-neon",
        "require_cross_vendor": True,
        "criteria": [{"id": "c1", "description": "quality"}],
    }
    same = EVAL_RUNNER.check_llm_rubric_policy(grader, candidate_vendor="google-deepmind")
    assert same["passed"] is False
    cross = EVAL_RUNNER.check_llm_rubric_policy(grader, candidate_vendor="anthropic")
    assert cross["passed"] is True


def test_score_promotion_and_compare_regressions() -> None:
    cap_suite = {
        "schema_version": "agent-toolkit/eval-suite@1",
        "suite_id": "cap-suite",
        "name": "Capability",
        "suite_type": "capability",
        "trials": 3,
        "thresholds": {"promote_pass_pow_k": 0.9},
        "cases": [
            {"id": "c-hard", "prompt": "hard"},
            {"id": "c-solved", "prompt": "solved"},
        ],
    }
    baseline_trials = [
        {"case_id": "c-hard", "passed": True},
        {"case_id": "c-hard", "passed": False},
        {"case_id": "c-hard", "passed": False},
        {"case_id": "c-solved", "passed": True},
        {"case_id": "c-solved", "passed": True},
        {"case_id": "c-solved", "passed": True},
    ]
    base_score = EVAL_RUNNER.score_results(baseline_trials, k=3, suite=cap_suite)
    assert base_score["promotion_candidates"] == ["c-solved"]

    regressed_trials = [
        {"case_id": "c-hard", "passed": True},
        {"case_id": "c-hard", "passed": False},
        {"case_id": "c-hard", "passed": False},
        {"case_id": "c-solved", "passed": True},
        {"case_id": "c-solved", "passed": True},
        {"case_id": "c-solved", "passed": False},
    ]
    cand_score = EVAL_RUNNER.score_results(regressed_trials, k=3, suite=cap_suite)
    diff = EVAL_RUNNER.compare_scorecards(base_score, cand_score)
    assert diff["passed"] is False
    assert [r["case_id"] for r in diff["regressions"]] == ["c-solved"]
