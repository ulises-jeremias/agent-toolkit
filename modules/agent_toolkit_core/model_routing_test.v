module agent_toolkit_core

import os

fn test_normalize_model_tier_and_builtin_defaults() {
	assert normalize_model_tier('economy') == 'economy'
	assert normalize_model_tier('CODER') == 'coder'
	assert normalize_model_tier('balanced') == 'coder'
	assert normalize_model_tier('orchestrator') == 'orchestrator'
	assert normalize_model_tier('quality') == 'orchestrator'
	assert normalize_model_tier('creative') == 'creative'
	assert normalize_model_tier('unknown-tier') == ''

	assert default_effort_for_model_tier('economy') == 'low'
	assert default_effort_for_model_tier('coder') == 'medium'
	assert default_effort_for_model_tier('orchestrator') == 'high'
	assert default_effort_for_model_tier('creative') == 'medium'

	assert default_model_for_category('economy', 'claude') == 'haiku'
	assert default_model_for_category('coder', 'claude') == 'sonnet'
	assert default_model_for_category('orchestrator', 'claude') == 'opus'
	assert default_model_for_category('creative', 'opencode') == 'google/gemini-4-hydrogen'
	assert default_model_for_category('economy', 'opencode') == 'nvidia/z-ai/glm-5.3-flash'
	assert default_model_for_category('coder', 'codex') == 'gpt-6-luna'
	assert default_model_for_category('orchestrator', 'muse') == 'muse-wonder-full-1.0'
}

fn test_resolve_loop_model_route_env_and_cli_override_and_effort() {
	old_tier := os.getenv('AGENT_TOOLKIT_MODEL_TIER')
	old_model := os.getenv('AGENT_TOOLKIT_LOOP_MODEL')
	old_eff := os.getenv('AGENT_TOOLKIT_LOOP_EFFORT')
	os.unsetenv('AGENT_TOOLKIT_MODEL_TIER')
	os.unsetenv('AGENT_TOOLKIT_LOOP_MODEL')
	os.unsetenv('AGENT_TOOLKIT_LOOP_EFFORT')
	defer {
		if old_tier.len > 0 {
			os.setenv('AGENT_TOOLKIT_MODEL_TIER', old_tier, true)
		} else {
			os.unsetenv('AGENT_TOOLKIT_MODEL_TIER')
		}
		if old_model.len > 0 {
			os.setenv('AGENT_TOOLKIT_LOOP_MODEL', old_model, true)
		} else {
			os.unsetenv('AGENT_TOOLKIT_LOOP_MODEL')
		}
		if old_eff.len > 0 {
			os.setenv('AGENT_TOOLKIT_LOOP_EFFORT', old_eff, true)
		} else {
			os.unsetenv('AGENT_TOOLKIT_LOOP_EFFORT')
		}
	}

	meta := LoopMeta{
		name:       'demo'
		tier:       'L1'
		model_tier: 'economy'
	}

	// Manifest model_tier resolves builtin category model & effort
	d1 := resolve_loop_model_route('', 'demo', meta, 'claude', '', '', '')
	assert d1.model_tier == 'economy'
	assert d1.model == 'haiku'
	assert d1.effort == 'low'

	// AGENT_TOOLKIT_MODEL_TIER overrides manifest model_tier
	os.setenv('AGENT_TOOLKIT_MODEL_TIER', 'orchestrator', true)
	d2 := resolve_loop_model_route('', 'demo', meta, 'claude', '', '', '')
	assert d2.model_tier == 'orchestrator'
	assert d2.model == 'opus'
	assert d2.effort == 'high'

	// Explicit --model-tier and --effort override AGENT_TOOLKIT_MODEL_TIER and tier effort
	d3 := resolve_loop_model_route('', 'demo', meta, 'opencode', 'creative', '', 'xhigh')
	assert d3.model_tier == 'creative'
	assert d3.model == 'google/gemini-4-hydrogen'
	assert d3.effort == 'xhigh'

	// Explicit --model wins over category tier model
	d4 := resolve_loop_model_route('', 'demo', meta, 'claude', 'economy', 'custom-sonnet', '')
	assert d4.model == 'custom-sonnet'
	assert d4.effort == 'low'
	assert d4.source == 'cli-flag'
}

fn test_resolve_loop_model_route_reads_model_routing_yaml() {
	old_tier := os.getenv('AGENT_TOOLKIT_MODEL_TIER')
	old_model := os.getenv('AGENT_TOOLKIT_LOOP_MODEL')
	old_eff := os.getenv('AGENT_TOOLKIT_LOOP_EFFORT')
	os.unsetenv('AGENT_TOOLKIT_MODEL_TIER')
	os.unsetenv('AGENT_TOOLKIT_LOOP_MODEL')
	os.unsetenv('AGENT_TOOLKIT_LOOP_EFFORT')
	defer {
		if old_tier.len > 0 {
			os.setenv('AGENT_TOOLKIT_MODEL_TIER', old_tier, true)
		} else {
			os.unsetenv('AGENT_TOOLKIT_MODEL_TIER')
		}
		if old_model.len > 0 {
			os.setenv('AGENT_TOOLKIT_LOOP_MODEL', old_model, true)
		} else {
			os.unsetenv('AGENT_TOOLKIT_LOOP_MODEL')
		}
		if old_eff.len > 0 {
			os.setenv('AGENT_TOOLKIT_LOOP_EFFORT', old_eff, true)
		} else {
			os.unsetenv('AGENT_TOOLKIT_LOOP_EFFORT')
		}
	}

	base := os.join_path(os.temp_dir(), 'at-routing-${os.getpid()}')
	cfg_dir := os.join_path(base, 'config')
	os.mkdir_all(cfg_dir) or { assert false, err.msg() }
	defer {
		os.rmdir_all(base) or {}
	}
	yaml_text := 'version: 1
tiers:
  economy:
    effort: low
    primary:
      - "opencode:nvidia/z-ai/glm-5.3-flash"
      - "claude:haiku"
    fallbacks:
      - "codex:gpt-5.6-luna"
  coder:
    effort: medium
    primary:
      - "opencode:opencode-go/kimi-k3.1-pro"
      - "claude:sonnet"
  orchestrator:
    effort: high
    primary:
      - "claude:opus"
      - "opencode:google/gemini-4-neon"
  creative:
    effort: medium
    primary:
      - "opencode:google/gemini-4-hydrogen"
loops:
  tier_defaults:
    L1:
      tier: economy
      runner: opencode
      model: nvidia/z-ai/glm-5.3-flash
      effort: low
  assignments:
    oss-pr-monitor:
      tier: L3
      runner: opencode
      model: opencode-go/gpt-6-luna
      effort: medium
'
	os.write_file(os.join_path(cfg_dir, 'model-routing.yaml'), yaml_text) or {
		assert false, err.msg()
	}

	// Assignment match
	d_assign := resolve_loop_model_route(base, 'oss-pr-monitor', LoopMeta{
		name: 'oss-pr-monitor'
		tier: 'L3'
	}, 'opencode', '', '', '')
	assert d_assign.model == 'opencode-go/gpt-6-luna'
	assert d_assign.effort == 'medium'

	// L1 tier_defaults fallback -> economy
	d_l1 := resolve_loop_model_route(base, 'daily-triage', LoopMeta{
		name: 'daily-triage'
		tier: 'L1'
	}, 'codex', '', '', '')
	assert d_l1.model_tier == 'economy'
	assert d_l1.model == 'gpt-5.6-luna'
	assert d_l1.effort == 'low'

	// AGENT_TOOLKIT_MODEL_TIER overrides YAML tier_defaults and picks YAML coder primary
	os.setenv('AGENT_TOOLKIT_MODEL_TIER', 'coder', true)
	d_coder := resolve_loop_model_route(base, 'daily-triage', LoopMeta{
		name: 'daily-triage'
		tier: 'L1'
	}, 'opencode', '', '', '')
	assert d_coder.model_tier == 'coder'
	assert d_coder.model == 'opencode-go/kimi-k3.1-pro'
	assert d_coder.effort == 'medium'
}

fn test_resolve_advisor_tier_and_cross_family_escalation() {
	assert resolve_advisor_tier('economy', 'architecture') == 'orchestrator'
	assert resolve_advisor_tier('coder', 'stuck') == 'orchestrator'
	assert resolve_advisor_tier('coder', 'security') == 'orchestrator'
	assert resolve_advisor_tier('orchestrator', 'architecture') == ''
	assert resolve_advisor_tier('coder', 'routine') == ''

	meta := LoopMeta{
		name:       'feature-loop'
		tier:       'L2'
		model_tier: 'coder'
	}

	// OpenAI coder (codex:gpt-6-luna) escalates to distinct vendor (anthropic claude:opus)
	adv_from_openai := resolve_advisor_route('', 'feature-loop', meta, 'codex', '', '', '', 'architecture')
	assert adv_from_openai.escalated
	assert adv_from_openai.base_family == 'openai'
	assert adv_from_openai.advisor_tier == 'orchestrator'
	assert adv_from_openai.advisor_family != 'openai'
	assert adv_from_openai.advisor_family == 'anthropic'
	assert adv_from_openai.advisor_effort == 'high'

	// Anthropic coder (claude:sonnet) escalates to distinct vendor (google/openai), never anthropic
	adv_from_anthropic := resolve_advisor_route('', 'feature-loop', meta, 'claude', '', '', '', 'security')
	assert adv_from_anthropic.escalated
	assert adv_from_anthropic.base_family == 'anthropic'
	assert adv_from_anthropic.advisor_family != 'anthropic'
	assert adv_from_anthropic.advisor_effort == 'high'

	// Orchestrator or non-gate stays non-escalated
	no_esc := resolve_advisor_route('', 'feature-loop', meta, 'claude', 'orchestrator', '', '', 'architecture')
	assert !no_esc.escalated
}
