module agent_toolkit_cli

import agent_toolkit_core
import cli

// build_root_command constructs the vlib/cli Command tree (docs/v/archive/vlib-cli-spike.md).
// Groups mirror docs/CLI_SURFACES.md. Nested families match cli_groups.v style.
// Production dispatch uses Command.parse + execute callbacks (see handlers.v).
pub fn build_root_command() cli.Command {
	ver := agent_toolkit_core.resolve_toolkit_version()
	mut app := cli.Command{
		name: 'agent-toolkit'
		description: 'Composable AI agent toolkit CLI (${ver})'
		version: ver
		posix_mode: true
		sort_flags: false
		sort_commands: false
		pre_execute: root_pre_exec
		execute: root_exec
		defaults: struct {
			help:    true
			version: false // custom -V / version command (contract: agent-toolkit <ver>)
			man:     false
		}
		examples: [
			'\$ agent-toolkit install --dry-run --offline',
			'\$ agent-toolkit doctor --json',
			'\$ agent-toolkit skills list',
		]
		learn_more: 'Run `agent-toolkit <command> --help` for details.\nConsumer vs advanced: docs/CLI_SURFACES.md'
	}
	app.add_flag(cli.Flag{
		flag: .bool
		name: 'json'
		description: 'Structured CommandResult JSON (most commands)'
		global: true
	})
	app.add_flag(cli.Flag{
		flag: .bool
		name: 'quiet'
		description: 'Suppress human output'
		global: true
	})
	app.add_flag(cli.Flag{
		flag: .bool
		name: 'version'
		abbrev: 'V'
		description: 'Print version'
	})
	app.add_commands([
		version_command(),
		install_command(),
		update_command(),
		uninstall_command(),
		doctor_command(),
		diff_command(),
		skills_command(),
		mcp_command(),
		plugin_command(),
		completion_command(),
		ci_wait_command(),
		insights_command(),
		build_command(),
		inventory_command(),
		matrix_command(),
	])
	promote_family_flags(mut app)
	app.setup()
	return app
}

fn version_command() cli.Command {
	return cli.Command{
		name: 'version'
		description: 'Print version'
		execute: atk_exec
		group: 'Meta'
	}
}

fn install_command() cli.Command {
	return cli.Command{
		name: 'install'
		description: 'Install profiles for detected AI tools'
		execute: atk_exec
		group: 'Consumer commands'
		flags: [
			cli.Flag{
				flag: .string
				name: 'tools'
				description: 'Comma-separated tools (default: auto-detect)'
			},
			cli.Flag{
				flag: .string
				name: 'skills'
				description: 'Comma-separated catalog Skill names to install (default: all Skills)'
			},
			cli.Flag{
				flag: .bool
				name: 'dry-run'
				description: 'Show what would happen without making changes'
			},
			cli.Flag{
				flag: .bool
				name: 'force'
				description: 'Overwrite existing files without prompting'
			},
			cli.Flag{
				flag: .bool
				name: 'offline'
				description: 'Use only bundled/cached data'
			},
		]
	}
}

fn update_command() cli.Command {
	return cli.Command{
		name: 'update'
		description: 'Refresh installed profiles from latest toolkit data'
		execute: atk_exec
		group: 'Consumer commands'
		flags: [
			cli.Flag{
				flag: .string
				name: 'tools'
				description: 'Comma-separated tools'
			},
			cli.Flag{
				flag: .bool
				name: 'check'
				description: 'Dry-run — show what would change without writing'
			},
			cli.Flag{
				flag: .string
				name: 'pin'
				description: 'Download capability data for a release before updating'
			},
		]
	}
}

fn uninstall_command() cli.Command {
	return cli.Command{
		name: 'uninstall'
		alias: 'rollback'
		description: 'Remove toolkit-owned files using install receipts (alias: rollback)'
		execute: atk_exec
		group: 'Consumer commands'
		flags: [
			cli.Flag{
				flag: .string
				name: 'tools'
				description: 'Comma-separated tools'
			},
			cli.Flag{
				flag: .bool
				name: 'dry-run'
				description: 'Show what would be removed without deleting'
			},
			cli.Flag{
				flag: .bool
				name: 'rollback'
				description: 'Alias for uninstall (removes toolkit-owned files)'
			},
		]
	}
}

fn doctor_command() cli.Command {
	return cli.Command{
		name: 'doctor'
		description: 'Check system health and tool availability'
		execute: atk_exec
		group: 'Consumer commands'
		flags: [
			cli.Flag{
				flag: .bool
				name: 'fix'
				description: 'Attempt auto-repair for missing profiles'
			},
			cli.Flag{
				flag: .bool
				name: 'provenance'
				description: 'Report capabilities/upstream.lock presence'
			},
			cli.Flag{
				flag: .bool
				name: 'security'
				description: 'Audit harness/MCP configs for secrets, unpinned npx, permissions, and file modes'
			},
			cli.Flag{
				flag: .string
				name: 'workspace'
				description: 'Workspace path for project-local security checks'
			},
		]
	}
}

fn diff_command() cli.Command {
	return cli.Command{
		name: 'diff'
		description: 'Show changes vs currently installed plugin bundles'
		execute: atk_exec
		group: 'Consumer commands'
		flags: [
			cli.Flag{
				flag: .string
				name: 'target'
				description: 'Target platform'
			},
			cli.Flag{
				flag: .string
				name: 'product'
				description: 'Product ID to diff'
			},
		]
	}
}

fn skills_command() cli.Command {
	// Flags live on the parent only; promote_family_flags marks them global so
	// `skills list --domain X` works without duplicating names on children.
	return cli.Command{
		name: 'skills'
		description: 'Skill management: sync, list, validate'
		execute: atk_exec
		group: 'Consumer commands'
		commands: [
			cli.Command{
				name: 'list'
				description: 'List skills grouped by domain'
				execute: atk_exec
			},
			cli.Command{
				name: 'sync'
				description: 'Sync skills to tool-specific directories'
				execute: atk_exec
			},
			cli.Command{
				name: 'validate'
				description: 'Validate SKILL.md frontmatter'
				execute: atk_exec
			},
		]
		flags: [
			cli.Flag{
				flag: .string
				name: 'domain'
				description: 'Filter by domain (list)'
			},
			cli.Flag{
				flag: .string
				name: 'tools'
				description: 'Comma-separated tools (sync)'
			},
		]
	}
}

fn mcp_command() cli.Command {
	return cli.Command{
		name: 'mcp'
		description: 'MCP provider management: setup, list, doctor'
		group: 'Consumer commands'
		commands: [
			cli.Command{
				name: 'list'
				description: 'List MCP providers'
				execute: atk_exec
			},
			cli.Command{
				name: 'setup'
				description: 'Interactive MCP setup'
				usage: '<provider>'
				execute: atk_exec
			},
			cli.Command{
				name: 'health'
				description: 'Check provider health'
				execute: atk_exec
			},
			cli.Command{
				name: 'doctor'
				description: 'MCP doctor checks'
				execute: atk_exec
			},
			cli.Command{
				name: 'uninstall'
				description: 'Remove MCP provider config'
				usage: '<provider>'
				execute: atk_exec
			},
		]
		flags: [
			cli.Flag{
				flag: .bool
				name: 'offline'
				description: 'Skip network lookups'
			},
		]
	}
}

fn plugin_command() cli.Command {
	return cli.Command{
		name: 'plugin'
		description: 'Plugin bundle management: sync, check'
		group: 'Consumer commands'
		commands: [
			cli.Command{
				name: 'sync'
				description: 'Sync canonical agents/skills into plugin bundles'
				execute: atk_exec
			},
			cli.Command{
				name: 'check'
				description: 'Verify plugin bundles are in sync'
				execute: atk_exec
			},
		]
	}
}

fn completion_command() cli.Command {
	return cli.Command{
		name: 'completion'
		description: 'Emit bash/zsh/fish/PowerShell completion scripts'
		group: 'Consumer commands'
		usage: '<bash|zsh|fish|powershell>'
		commands: [
			cli.Command{
				name: 'bash'
				description: 'Bash completion script'
				execute: atk_exec
			},
			cli.Command{
				name: 'zsh'
				description: 'Zsh completion script'
				execute: atk_exec
			},
			cli.Command{
				name: 'fish'
				description: 'Fish completion script'
				execute: atk_exec
			},
			cli.Command{
				name: 'powershell'
				description: 'PowerShell completion script'
				execute: atk_exec
			},
		]
	}
}

fn ci_wait_command() cli.Command {
	return cli.Command{
		name: 'ci-wait'
		description: 'Wait for PR checks (bin/ci-wait parity)'
		execute: atk_exec
		group: 'Advanced commands'
		usage: '<repo> <pr> [--timeout SECS]'
		flags: [
			cli.Flag{
				flag: .string
				name: 'repo'
				description: 'Target repo (owner/repo)'
			},
			cli.Flag{
				flag: .string
				name: 'pr'
				description: 'Target PR number'
			},
			cli.Flag{
				flag: .int
				name: 'timeout'
				description: 'Timeout seconds (default 1800)'
			},
		]
	}
}

fn insights_command() cli.Command {
	return cli.Command{
		name: 'insights'
		description: 'AI tool usage insights — opencode, cursor, claude, windsurf, copilot, codex, all'
		execute: atk_exec
		group: 'Advanced commands'
		usage: '[TOOL] [--days N] [--output PATH] [--no-llm]'
		flags: [
			cli.Flag{
				flag: .int
				name: 'days'
				description: 'Limit to last N days (opencode, claude, windsurf)'
			},
			cli.Flag{
				flag: .string
				name: 'output'
				description: 'Save HTML report to PATH'
			},
			cli.Flag{
				flag: .bool
				name: 'no-llm'
				description: 'Skip LLM analysis; raw stats only'
			},
		]
	}
}

fn build_command() cli.Command {
	return cli.Command{
		name: 'build'
		description: 'Compile canonical capabilities into target-native artifacts'
		execute: atk_exec
		group: 'Advanced commands'
		flags: [
			cli.Flag{
				flag: .bool
				name: 'check'
				description: 'Dry-run + compare to plugins/'
			},
			cli.Flag{
				flag: .string
				name: 'target'
				description: 'Target id'
			},
			cli.Flag{
				flag: .string
				name: 'product'
				description: 'Product id'
			},
			cli.Flag{
				flag: .string
				name: 'output'
				description: 'Output directory'
			},
		]
	}
}

fn inventory_command() cli.Command {
	return cli.Command{
		name: 'inventory'
		description: 'List all canonical skills, agents, and products'
		execute: atk_exec
		group: 'Advanced commands'
	}
}

fn matrix_command() cli.Command {
	return cli.Command{
		name: 'matrix'
		description: 'Show platform capability matrix'
		execute: atk_exec
		group: 'Advanced commands'
	}
}

// command_matches mirrors cli.Command.matches (private in vlib).
fn command_matches(cmd cli.Command, token string) bool {
	return cmd.name == token || (cmd.alias.len > 0 && cmd.alias == token)
}

// find_command returns a top-level command by name or alias.
fn find_command(root cli.Command, token string) ?cli.Command {
	for c in root.commands {
		if command_matches(c, token) {
			return c
		}
	}
	return none
}

// resolve_command_name maps argv token to canonical command name (aliases → primary).
fn resolve_command_name(root cli.Command, token string) ?string {
	c := find_command(root, token) or { return none }
	return c.name
}

