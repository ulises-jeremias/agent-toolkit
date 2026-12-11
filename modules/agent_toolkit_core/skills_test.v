module agent_toolkit_core

import os

fn test_skills_list_and_validate() {
	base := os.join_path(os.temp_dir(), 'at-skills-${os.getpid()}')
	skill_dir := os.join_path(base, 'skills', 'core', 'assistant')
	os.mkdir_all(skill_dir) or { assert false, err.msg() }
	os.mkdir_all(os.join_path(base, 'catalogs')) or { assert false, err.msg() }
	defer {
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(skill_dir, 'SKILL.md'), '---\nname: assistant\ndescription: Helps with repos\n---\n\n# Assistant\n') or {
		assert false, err.msg()
		return
	}
	os.write_file(os.join_path(base, 'catalogs', 'skills-layout.json'), '{"layout":"x","groups":{"core":["assistant"]},"skills":[{"id":"core/assistant","name":"assistant","domain":"core"}]}') or {
		assert false, err.msg()
		return
	}
	listed := run_skills(SkillsOptions{
		subcommand: 'list'
		toolkit_root: base
	})
	assert listed.ok
	assert listed.message.contains('assistant')
	assert listed.count == 1

	bad_domain := run_skills(SkillsOptions{
		subcommand: 'list'
		domain: 'nope'
		toolkit_root: base
	})
	assert !bad_domain.ok

	valid := run_skills(SkillsOptions{
		subcommand: 'validate'
		toolkit_root: base
	})
	assert valid.ok
	assert valid.errors == 0
}

fn test_skills_sync_copy_and_cursor_index() {
	base := os.join_path(os.temp_dir(), 'at-skills-sync-${os.getpid()}')
	home := os.join_path(base, 'home')
	skill_dir := os.join_path(base, 'skills', 'core', 'assistant')
	os.mkdir_all(skill_dir) or { assert false, err.msg() }
	os.mkdir_all(os.join_path(base, 'catalogs')) or { assert false, err.msg() }
	os.mkdir_all(home) or { assert false, err.msg() }
	defer {
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(skill_dir, 'SKILL.md'), '---\nname: assistant\ndescription: Helps\n---\n') or {
		assert false, err.msg()
		return
	}
	os.write_file(os.join_path(base, 'catalogs', 'skills-layout.json'), '{"skills":[{"id":"core/assistant","name":"assistant","domain":"core"}]}') or {
		assert false, err.msg()
		return
	}
	sync := run_skills(SkillsOptions{
		subcommand: 'sync'
		tools: ['claude-code', 'cursor']
		home_dir: home
		toolkit_root: base
	})
	assert sync.ok
	assert os.is_file(os.join_path(home, '.claude', 'skills', 'assistant', 'SKILL.md'))
	idx := os.read_file(os.join_path(home, '.cursor', 'skills-index.json')) or { '' }
	assert idx.contains('"assistant"')
}

fn test_skills_unknown_subcommand() {
	r := run_skills(SkillsOptions{
		subcommand: 'explode'
	})
	assert !r.ok
	assert r.message.contains('Unknown subcommand')
}

fn test_skills_reject_duplicate_install_names() {
	base := os.join_path(os.temp_dir(), 'at-skills-duplicates-${os.getpid()}')
	os.mkdir_all(os.join_path(base, 'catalogs')) or { assert false, err.msg() }
	defer {
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(base, 'catalogs', 'skills-layout.json'), '{"skills":[{"id":"review/shared","name":"shared","domain":"review"},{"id":"design/shared","name":"shared","domain":"design"}]}') or {
		assert false, err.msg()
		return
	}
	result := run_skills(SkillsOptions{
		subcommand: 'list'
		toolkit_root: base
	})
	assert !result.ok
	assert result.message.contains('Duplicate skill name')
}

fn test_path_scoped_steering_rules_and_glob_matching() {
	assert match_steering_glob('src/**/*.ts', 'src/index.ts')
	assert match_steering_glob('src/**/*.ts', 'src/nested/deep/app.ts')
	assert !match_steering_glob('src/**/*.ts', 'src/index.js')
	assert match_steering_glob('**/*.v', 'modules/agent_toolkit_core/doctor.v')
	assert !match_steering_glob('*.md', 'docs/SKILLS.md')

	base := os.join_path(os.temp_dir(), 'at-steering-${os.getpid()}')
	rules_dir := os.join_path(base, '.veasel', 'rules')
	os.mkdir_all(rules_dir) or { assert false, err.msg() }
	defer {
		os.rmdir_all(base) or {}
	}

	os.write_file(os.join_path(rules_dir, '00-global.md'), '---\ndescription: Global hygiene\nalwaysApply: true\n---\nNever skip tests.\n') or {
		assert false, err.msg()
		return
	}
	os.write_file(os.join_path(rules_dir, '10-v-modules.md'), '---\npaths:\n  - "modules/**/*.v"\nfileMatch: ["*.vsh"]\n---\nFollow sequential V rules.\n') or {
		assert false, err.msg()
		return
	}
	os.write_file(os.join_path(rules_dir, '20-frontend.md'), '---\npaths: ["src/**/*.tsx", "src/**/*.css"]\n---\nKeep CSS tokens consistent.\n') or {
		assert false, err.msg()
		return
	}

	rules := load_workspace_steering_rules(base)
	assert rules.len == 3
	assert rules[0].always_apply
	assert !rules[1].always_apply
	assert rules[1].paths == ['modules/**/*.v', '*.vsh']

	v_matches := match_steering_rules(rules, ['modules/agent_toolkit_core/doctor.v'])
	assert v_matches.len == 2
	assert v_matches[0].name == '00-global'
	assert v_matches[1].name == '10-v-modules'

	ts_matches := match_steering_rules(rules, ['src/components/Button.tsx'])
	assert ts_matches.len == 2
	assert ts_matches[1].name == '20-frontend'

	other_matches := match_steering_rules(rules, ['README.md'])
	assert other_matches.len == 1
	assert other_matches[0].name == '00-global'
}
