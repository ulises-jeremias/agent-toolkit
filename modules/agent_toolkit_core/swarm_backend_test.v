module agent_toolkit_core

fn test_headless_always_available() {
	d := doctor_backend('headless')
	assert d.available
	assert d.name == 'headless'
}

fn test_unknown_backend() {
	d := doctor_backend('nope')
	assert !d.available
}

fn test_resolve_auto_falls_back() {
	// auto may pick herdr/tmux if installed; still a known name
	n := resolve_swarm_backend('auto')
	assert n in ['herdr', 'tmux', 'headless']
	forced := resolve_swarm_backend('headless')
	assert forced == 'headless'
}

fn test_runner_command_uses_quoted_model_for_supported_runners() {
	opencode := herdr_runner_cmd_for_model('opencode', 'reviewer', 'Review this', '.', '', 'model/with quote')
	assert opencode.contains('opencode --model ' + shell_quote('model/with quote') + ' --agent ' + shell_quote('reviewer'))
	codex := herdr_runner_cmd_for_model('codex', 'reviewer', 'Review this', '.', '', 'o3-mini')
	assert codex.contains('codex -m ' + shell_quote('o3-mini') + ' -C')
	assert herdr_runner_cmd_for_model('muse', 'reviewer', 'Review this', '.', '', 'auto') == herdr_runner_cmd('muse',
		'reviewer', 'Review this', '.', '')
}

fn test_claude_swarm_runner_uses_native_approval_not_permission_bypass() {
	for command in [
		herdr_runner_cmd('claude', 'implementer', '', '.', ''),
		herdr_runner_cmd('claude', 'implementer', 'Fix the bug', '.', ''),
		herdr_runner_cmd('claude', 'implementer', 'Fix the bug', '.', '/tmp/swarm prompt.md'),
		herdr_runner_cmd_for_model('claude', 'implementer', 'Fix the bug', '.', '', 'sonnet'),
	] {
		assert command.starts_with('claude')
		assert !command.contains('--dangerously-skip-permissions')
		assert !command.contains('--permission-mode bypassPermissions')
	}
	prompt_command := herdr_runner_cmd('claude', 'reviewer', 'Review this', '.', '/tmp/swarm prompt.md')
	assert prompt_command.contains('--append-system-prompt-file ' + shell_quote('/tmp/swarm prompt.md'))
	assert prompt_command.contains('"\$(cat ' + shell_quote('/tmp/swarm prompt.md') + ')"')
}

fn test_swarm_model_profiles_cover_tiers_and_runners_without_retired_models() {
	profiles := swarm_model_profiles()
	for tier in ['economy', 'balanced', 'quality', 'private'] {
		assert tier in profiles, 'missing profile tier: ${tier}'
		for runner in ['opencode', 'claude', 'codex', 'cursor', 'copilot', 'muse'] {
			model := profiles[tier][runner] or { '' }
			assert model.len > 0, 'empty model for ${tier}/${runner}'
			assert model !in ['o3-mini', 'o4-mini', 'gpt-4o', 'gpt-4o-mini', 'composer-1', 'composer-2']
		}
	}
	assert profiles['economy']['opencode'] == 'nvidia/z-ai/glm-5.3-flash'
	assert profiles['balanced']['codex'] == 'gpt-6-luna'
	assert profiles['quality']['codex'] == 'gpt-6.2-sol'
	assert profiles['balanced']['claude'] == 'sonnet'
}
