module agent_toolkit_core

import os
import yaml

pub const valid_model_tiers = ['economy', 'coder', 'orchestrator', 'creative']

pub struct ModelRouteDecision {
pub:
	model_tier string
	runner     string
	model      string
	effort     string
	source     string
}

struct ModelRoutingTierYaml {
	effort    string
	primary   []string
	fallbacks []string
}

struct ModelRoutingLoopEntryYaml {
	tier   string
	runner string
	model  string
	effort string
}

struct ModelRoutingLoopsYaml {
	tier_defaults map[string]ModelRoutingLoopEntryYaml
	assignments   map[string]ModelRoutingLoopEntryYaml
}

struct ModelRoutingPolicyYaml {
	default_coding_tier string
	default_triage_tier string
}

struct ModelRoutingFileYaml {
	version int
	policy  ModelRoutingPolicyYaml
	tiers   map[string]ModelRoutingTierYaml
	loops   ModelRoutingLoopsYaml
}

// normalize_model_tier canonicalizes category tier names and returns '' when invalid.
pub fn normalize_model_tier(raw string) string {
	t := raw.trim_space().to_lower()
	return match t {
		'economy', 'fast', 'cheap', 'triage' { 'economy' }
		'coder', 'balanced', 'coding', 'code' { 'coder' }
		'orchestrator', 'quality', 'architect', 'review' { 'orchestrator' }
		'creative', 'multimodal', 'design' { 'creative' }
		else { '' }
	}
}

// default_effort_for_model_tier returns the canonical thinking effort for a category tier.
pub fn default_effort_for_model_tier(tier string) string {
	return match normalize_model_tier(tier) {
		'economy' { 'low' }
		'coder' { 'medium' }
		'orchestrator' { 'high' }
		'creative' { 'medium' }
		else { '' }
	}
}

// default_model_for_category resolves the built-in default model for (category_tier, runner).
pub fn default_model_for_category(tier string, runner string) string {
	norm_tier := normalize_model_tier(tier)
	norm_runner := resolve_loop_runner(runner)
	effective_runner := if norm_runner != '' && norm_runner != 'auto' {
		norm_runner
	} else {
		runner.trim_space().to_lower()
	}
	return match norm_tier {
		'economy' {
			match effective_runner {
				'opencode' { 'nvidia/z-ai/glm-5.3-flash' }
				'claude' { 'haiku' }
				'codex' { 'gpt-5.6-luna' }
				'copilot' { 'claude-haiku-5.5' }
				'muse' { 'muse-ember-1.0' }
				'cursor' { 'auto' }
				else { '' }
			}
		}
		'coder' {
			match effective_runner {
				'opencode' { 'opencode-go/gpt-6-luna' }
				'claude' { 'sonnet' }
				'codex' { 'gpt-6-luna' }
				'copilot' { 'gpt-6-luna' }
				'muse' { 'muse-spark-1.3' }
				'cursor' { 'auto' }
				else { '' }
			}
		}
		'orchestrator' {
			match effective_runner {
				'opencode' { 'google/gemini-4-neon' }
				'claude' { 'opus' }
				'codex' { 'gpt-6.2-sol' }
				'copilot' { 'claude-sonnet-5.5' }
				'muse' { 'muse-wonder-full-1.0' }
				'cursor' { 'auto' }
				else { '' }
			}
		}
		'creative' {
			match effective_runner {
				'opencode' { 'google/gemini-4-hydrogen' }
				'claude' { 'sonnet' }
				'codex' { 'gpt-6-luna' }
				'copilot' { 'gpt-6-luna' }
				'muse' { 'muse-wonder-1.0' }
				'cursor' { 'auto' }
				else { '' }
			}
		}
		else {
			''
		}
	}
}

fn find_model_routing_config(ws string) string {
	if ws.trim_space().len == 0 {
		return ''
	}
	candidates := [
		os.join_path(ws, 'config', 'model-routing.yaml'),
		os.join_path(ws, 'model-routing.yaml'),
	]
	for p in candidates {
		if os.is_file(p) {
			return p
		}
	}
	return ''
}

fn load_model_routing_yaml(ws string) ?ModelRoutingFileYaml {
	path := find_model_routing_config(ws)
	if path.len == 0 {
		return none
	}
	text := os.read_file(path) or { return none }
	if text.trim_space().len == 0 {
		return none
	}
	parsed := yaml.decode[ModelRoutingFileYaml](text) or { return none }
	return parsed
}

fn runner_model_from_spec(spec string, runner string) string {
	trimmed := spec.trim_space()
	idx := trimmed.index(':') or { return '' }
	spec_runner := trimmed[..idx].trim_space().to_lower()
	spec_model := trimmed[idx + 1..].trim_space()
	if spec_model.len == 0 {
		return ''
	}
	if spec_runner == runner {
		return spec_model
	}
	if spec_runner == 'agent' && runner == 'cursor' {
		return spec_model
	}
	return ''
}

fn pick_tier_model_from_yaml(tier_cfg ModelRoutingTierYaml, runner string) string {
	for spec in tier_cfg.primary {
		m := runner_model_from_spec(spec, runner)
		if m.len > 0 {
			return m
		}
	}
	for spec in tier_cfg.fallbacks {
		m := runner_model_from_spec(spec, runner)
		if m.len > 0 {
			return m
		}
	}
	return ''
}

// resolve_model_tier resolves category tier using precedence:
// explicit flag > AGENT_TOOLKIT_MODEL_TIER > manifest model_tier > config/model-routing.yaml loop assignment/tier_defaults.
pub fn resolve_model_tier(explicit string, meta_tier string, ws string, loop_name string, safety_tier string) (string, string) {
	if norm := valid_tier_or_none(explicit) {
		return norm, 'cli-flag'
	}
	env_tier := os.getenv('AGENT_TOOLKIT_MODEL_TIER')
	if norm := valid_tier_or_none(env_tier) {
		return norm, 'env'
	}
	if norm := valid_tier_or_none(meta_tier) {
		return norm, 'loop-manifest'
	}
	if cfg := load_model_routing_yaml(ws) {
		if loop_name != '' && loop_name in cfg.loops.assignments {
			entry := cfg.loops.assignments[loop_name]
			if norm := valid_tier_or_none(entry.tier) {
				return norm, 'model-routing.yaml:assignment'
			}
			// Assignment may reference L1/L2/L3 safety tier; check tier_defaults then default safety mapping
			if entry.tier in cfg.loops.tier_defaults {
				td := cfg.loops.tier_defaults[entry.tier]
				if norm := valid_tier_or_none(td.tier) {
					return norm, 'model-routing.yaml:tier_defaults'
				}
			}
			if fallback_cat := safety_tier_default_category(entry.tier) {
				return fallback_cat, 'model-routing.yaml:assignment'
			}
		}
		if safety_tier != '' && safety_tier in cfg.loops.tier_defaults {
			td := cfg.loops.tier_defaults[safety_tier]
			if norm := valid_tier_or_none(td.tier) {
				return norm, 'model-routing.yaml:tier_defaults'
			}
		}
		if safety_tier != '' {
			if fallback_cat := safety_tier_default_category(safety_tier) {
				return fallback_cat, 'model-routing.yaml:safety_tier'
			}
		}
	}
	return '', ''
}

fn safety_tier_default_category(safety_tier string) ?string {
	return match safety_tier.trim_space().to_upper() {
		'L1' { 'economy' }
		'L2', 'L3' { 'coder' }
		else { none }
	}
}

fn valid_tier_or_none(raw string) ?string {
	norm := normalize_model_tier(raw)
	if norm.len == 0 {
		return none
	}
	return norm
}

// resolve_loop_model_route resolves effective runner/model/effort honoring:
// - Explicit model/effort flags & AGENT_TOOLKIT_LOOP_MODEL / AGENT_TOOLKIT_LOOP_EFFORT
// - Loop/Workflow manifest fields (model_tier, model, effort)
// - AGENT_TOOLKIT_MODEL_TIER & --model-tier
// - Workspace config/model-routing.yaml tiers & loop assignments
// - Built-in category defaults when a category tier is explicitly selected
pub fn resolve_loop_model_route(ws string, loop_name string, meta LoopMeta, runner_name string, explicit_tier string, explicit_model string, explicit_effort string) ModelRouteDecision {
	cat_tier, tier_src := resolve_model_tier(explicit_tier, meta.model_tier, ws, loop_name, meta.tier)
	cfg := load_model_routing_yaml(ws)
	has_cfg := cfg != none

	// Determine effective model: explicit --model > AGENT_TOOLKIT_LOOP_MODEL > meta.model > category tier routing
	mut model := ''
	mut model_src := ''
	if explicit_model.trim_space() != '' {
		model = explicit_model.trim_space()
		model_src = 'cli-flag'
	} else if os.getenv('AGENT_TOOLKIT_LOOP_MODEL').trim_space() != '' {
		model = os.getenv('AGENT_TOOLKIT_LOOP_MODEL').trim_space()
		model_src = 'env'
	} else if meta.model.trim_space() != '' {
		model = meta.model.trim_space()
		model_src = 'loop-manifest'
	} else {
		// Check workspace config/model-routing.yaml loop assignment first when no higher tier override is active
		if routing := cfg {
			if explicit_tier.trim_space() == '' && os.getenv('AGENT_TOOLKIT_MODEL_TIER').trim_space() == ''
				&& meta.model_tier.trim_space() == '' && loop_name in routing.loops.assignments {
				assign := routing.loops.assignments[loop_name]
				if assign.model.trim_space() != ''
					&& (assign.runner.trim_space() == '' || assign.runner.trim_space() == runner_name) {
					model = assign.model.trim_space()
					model_src = 'model-routing.yaml:assignment'
				}
			}
		}
		if model == '' && cat_tier != '' {
			if routing := cfg {
				if cat_tier in routing.tiers {
					picked := pick_tier_model_from_yaml(routing.tiers[cat_tier], runner_name)
					if picked != '' {
						model = picked
						model_src = 'model-routing.yaml:tiers.${cat_tier}'
					}
				}
				if model == '' && meta.tier in routing.loops.tier_defaults {
					td := routing.loops.tier_defaults[meta.tier]
					if td.model.trim_space() != ''
						&& (td.runner.trim_space() == '' || td.runner.trim_space() == runner_name)
						&& (td.tier == '' || normalize_model_tier(td.tier) == cat_tier) {
						model = td.model.trim_space()
						model_src = 'model-routing.yaml:tier_defaults'
					}
				}
			}
			if model == '' {
				model = default_model_for_category(cat_tier, runner_name)
				if model != '' {
					model_src = if tier_src != '' { '${tier_src}:builtin' } else { 'builtin' }
				}
			}
		}
	}

	// Determine effective effort: --effort > AGENT_TOOLKIT_LOOP_EFFORT > meta.effort > yaml tier effort > builtin tier effort
	mut effort := resolve_loop_effort(explicit_effort, meta.effort)
	if effort == '' && cat_tier != '' {
		if routing := cfg {
			if explicit_tier.trim_space() == '' && os.getenv('AGENT_TOOLKIT_MODEL_TIER').trim_space() == ''
				&& meta.model_tier.trim_space() == '' && loop_name in routing.loops.assignments {
				assign_eff := resolve_loop_effort('', routing.loops.assignments[loop_name].effort)
				if assign_eff != '' {
					effort = assign_eff
				}
			}
			if effort == '' && cat_tier in routing.tiers {
				yaml_eff := resolve_loop_effort('', routing.tiers[cat_tier].effort)
				if yaml_eff != '' {
					effort = yaml_eff
				}
			}
			if effort == '' && meta.tier in routing.loops.tier_defaults {
				td_eff := resolve_loop_effort('', routing.loops.tier_defaults[meta.tier].effort)
				if td_eff != '' {
					effort = td_eff
				}
			}
		}
		if effort == '' {
			effort = default_effort_for_model_tier(cat_tier)
		}
	}

	_ = has_cfg
	final_source := if model_src != '' { model_src } else { tier_src }
	return ModelRouteDecision{
		model_tier: cat_tier
		runner:     runner_name
		model:      model
		effort:     effort
		source:     final_source
	}
}

pub const advisor_escalation_gates = ['architecture', 'stuck', 'security', 'review', 'irreversible']

pub struct AdvisorRouteDecision {
pub:
	base           ModelRouteDecision
	escalated      bool
	gate           string
	base_family    string
	advisor_tier   string
	advisor_runner string
	advisor_model  string
	advisor_effort string
	advisor_family string
	reason         string
}

// model_vendor_family infers the primary vendor family for cross-family escalation checks.
pub fn model_vendor_family(runner string, model string) string {
	m := model.trim_space().to_lower()
	r := runner.trim_space().to_lower()
	if m.contains('claude') || m in ['haiku', 'sonnet', 'opus'] || m.starts_with('anthropic/') {
		return 'anthropic'
	}
	if m.contains('gemini') || m.starts_with('google/') {
		return 'google'
	}
	if m.contains('gpt') || m.contains('codex') || m.starts_with('openai/') || m.starts_with('o3')
		|| m.starts_with('o4') {
		return 'openai'
	}
	if m.contains('glm') || m.contains('z-ai/') {
		return 'z-ai'
	}
	if m.contains('kimi') || m.contains('moonshot') {
		return 'moonshot'
	}
	if m.contains('muse') {
		return 'muse'
	}
	return match r {
		'claude' { 'anthropic' }
		'codex' { 'openai' }
		'muse' { 'muse' }
		'copilot' { 'openai' }
		else { '' }
	}
}

// resolve_advisor_tier escalates economy/coder checkpoints to 'orchestrator'.
// Returns '' when already on orchestrator or when the checkpoint is routine.
pub fn resolve_advisor_tier(base_tier string, gate string) string {
	g := gate.trim_space().to_lower()
	if g !in advisor_escalation_gates {
		return ''
	}
	norm := normalize_model_tier(base_tier)
	if norm in ['economy', 'coder', 'creative', ''] {
		return 'orchestrator'
	}
	return ''
}

fn split_runner_model_spec(spec string) (string, string) {
	trimmed := spec.trim_space()
	idx := trimmed.index(':') or { return '', '' }
	return trimmed[..idx].trim_space().to_lower(), trimmed[idx + 1..].trim_space()
}

// resolve_advisor_route keeps baseline work on economy/coder and escalates
// architecture, stuck, or security checkpoints to a distinct-vendor orchestrator advisor.
pub fn resolve_advisor_route(ws string, loop_name string, meta LoopMeta, runner_name string, explicit_tier string, explicit_model string, explicit_effort string, gate string) AdvisorRouteDecision {
	base := resolve_loop_model_route(ws, loop_name, meta, runner_name, explicit_tier, explicit_model, explicit_effort)
	base_family := model_vendor_family(base.runner, base.model)
	adv_tier := resolve_advisor_tier(base.model_tier, gate)
	if adv_tier == '' {
		reason := if normalize_model_tier(base.model_tier) == 'orchestrator' {
			'already running at orchestrator tier'
		} else {
			'gate does not require advisor escalation'
		}
		return AdvisorRouteDecision{
			base:        base
			escalated:   false
			gate:        gate.trim_space().to_lower()
			base_family: base_family
			reason:      reason
		}
	}

	// Collect candidate orchestrator pairs: workspace YAML orchestrator tier first, then built-ins
	mut candidates := [][]string{}
	if routing := load_model_routing_yaml(ws) {
		if 'orchestrator' in routing.tiers {
			for spec in routing.tiers['orchestrator'].primary {
				cr, cm := split_runner_model_spec(spec)
				if cr.len > 0 && cm.len > 0 {
					candidates << [cr, cm]
				}
			}
			for spec in routing.tiers['orchestrator'].fallbacks {
				cr, cm := split_runner_model_spec(spec)
				if cr.len > 0 && cm.len > 0 {
					candidates << [cr, cm]
				}
			}
		}
	}
	// Built-in cross-vendor orchestrator defaults
	candidates << ['claude', 'opus']
	candidates << ['opencode', 'google/gemini-4-neon']
	candidates << ['codex', 'gpt-6.2-sol']
	candidates << ['muse', 'muse-wonder-full-1.0']

	mut adv_runner := ''
	mut adv_model := ''
	mut adv_family := ''
	for pair in candidates {
		cr := pair[0]
		cm := pair[1]
		fam := model_vendor_family(cr, cm)
		if fam != '' && fam != base_family {
			adv_runner = cr
			adv_model = cm
			adv_family = fam
			break
		}
	}
	return AdvisorRouteDecision{
		base:           base
		escalated:      adv_model.len > 0
		gate:           gate.trim_space().to_lower()
		base_family:    base_family
		advisor_tier:   adv_tier
		advisor_runner: adv_runner
		advisor_model:  adv_model
		advisor_effort: default_effort_for_model_tier(adv_tier)
		advisor_family: adv_family
		reason:         'checkpoint escalation from ${base_family} ${base.model_tier} to ${adv_family} ${adv_tier}'
	}
}
