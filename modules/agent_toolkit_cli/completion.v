module agent_toolkit_cli

const completion_shells = ['bash', 'zsh', 'fish', 'powershell']

const completion_commands = 'install update uninstall doctor diff skills mcp plugin ci-wait insights build inventory matrix completion help version'

const completion_install_tools = 'claude-code cursor opencode copilot windsurf pi muse-code'

fn completion_help_text() string {
	return 'Usage: agent-toolkit completion <bash|zsh|fish|powershell>

Emit a shell completion script for the V CLI. Install examples:

  agent-toolkit completion bash >> ~/.bashrc
  agent-toolkit completion zsh  >> ~/.zshrc
  agent-toolkit completion fish > ~/.config/fish/completions/agent-toolkit.fish
  agent-toolkit completion powershell >> \$PROFILE
'
}

fn run_completion(args []string) int {
	if args.len == 0 || args[0] in ['-h', '--help', 'help'] {
		print(completion_help_text())
		return 0
	}
	shell := args[0].to_lower()
	script := completion_script(shell) or {
		eprintln('Unknown shell: ${shell}')
		eprintln('Supported: ${completion_shells.join(', ')}')
		return 2
	}
	print(script)
	if !script.ends_with('\n') {
		print('\n')
	}
	return 0
}

fn completion_script(shell string) !string {
	return match shell {
		'bash' { completion_bash() }
		'zsh' { completion_zsh() }
		'fish' { completion_fish() }
		'powershell', 'pwsh' { completion_powershell() }
		else { error('unknown shell') }
	}
}

fn completion_bash() string {
	return '# agent-toolkit bash completion
_agent_toolkit_completions() {
    local cur prev words cword
    _init_completion || return
    local commands="' + completion_commands + '"
    local install_tools="' + completion_install_tools + '"
    if [[ \$cword -eq 1 ]]; then
        COMPREPLY=( \$(compgen -W "\$commands" -- "\$cur") )
        return
    fi
    case "\${words[1]}" in
        install|update)
            COMPREPLY=( \$(compgen -W "--tools --dry-run --force --offline --check --pin --help \$install_tools" -- "\$cur") )
            ;;
        completion)
            COMPREPLY=( \$(compgen -W "bash zsh fish powershell" -- "\$cur") )
            ;;
        *)
            COMPREPLY=( \$(compgen -W "--help --json --quiet" -- "\$cur") )
            ;;
    esac
}
complete -F _agent_toolkit_completions agent-toolkit
complete -F _agent_toolkit_completions agent-toolkit-cli
'
}

fn completion_zsh() string {
	return '#compdef agent-toolkit agent-toolkit-cli
_agent_toolkit() {
    local -a commands install_tools
    commands=(' + completion_commands + ')
    install_tools=(' + completion_install_tools + ')
    _arguments -C "1:command:->command" "*::arg:->args"
    case \$state in
        command)
            _describe "command" commands
            ;;
        args)
            case \$words[1] in
                completion)
                    _arguments "1:shell:(bash zsh fish powershell)"
                    ;;
                install|update)
                    _arguments "--tools[Tools]:tool:(\$install_tools)" "--dry-run" "--force" "--help"
                    ;;
            esac
            ;;
    esac
}
_agent_toolkit "\$@"
'
}

fn completion_fish() string {
	mut lines := []string{}
	lines << '# agent-toolkit fish completion'
	lines << 'complete -c agent-toolkit -f'
	lines << 'complete -c agent-toolkit-cli -f'
	lines << "complete -c agent-toolkit -n '__fish_use_subcommand' -a '${completion_commands}'"
	lines << "complete -c agent-toolkit-cli -n '__fish_use_subcommand' -a '${completion_commands}'"
	lines << "complete -c agent-toolkit -n '__fish_seen_subcommand_from completion' -a 'bash zsh fish powershell'"
	return lines.join('\n') + '\n'
}

fn completion_powershell() string {
	return 'Register-ArgumentCompleter -Native -CommandName agent-toolkit,agent-toolkit-cli -ScriptBlock {
    param(\$wordToComplete, \$commandAst, \$cursorPosition)
    \$cmds = @(\'install\',\'update\',\'uninstall\',\'doctor\',\'diff\',\'skills\',\'mcp\',\'plugin\',\'ci-wait\',\'insights\',\'build\',\'inventory\',\'matrix\',\'completion\',\'help\',\'version\')
    \$shells = @(\'bash\',\'zsh\',\'fish\',\'powershell\')
    \$tokens = \$commandAst.CommandElements | ForEach-Object { \$_.ToString() }
    if (\$tokens.Count -le 2) {
        \$cmds | Where-Object { \$_ -like "\$wordToComplete*" } | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new(\$_, \$_, \'ParameterValue\', \$_)
        }
        return
    }
    if (\$tokens[1] -eq \'completion\') {
        \$shells | Where-Object { \$_ -like "\$wordToComplete*" } | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new(\$_, \$_, \'ParameterValue\', \$_)
        }
    }
}
'
}
