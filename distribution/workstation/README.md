# Workstation provisioning adapter (`dotfiles` / HorneroOS)

<div align="center">

[![Release](https://img.shields.io/github/v/release/ulises-jeremias/agent-toolkit?style=flat&label=release&labelColor=1f2937&color=16a34a)](https://github.com/ulises-jeremias/agent-toolkit/releases/latest)
[![AUR](https://img.shields.io/aur/version/agent-toolkit-bin?style=flat&label=AUR&labelColor=1f2937&logo=archlinux&logoColor=white)](https://aur.archlinux.org/packages/agent-toolkit-bin)
[![Homebrew](https://img.shields.io/badge/Homebrew-ulises--jeremias%2Ftap-ea580c?style=flat&labelColor=1f2937&logo=homebrew&logoColor=white)](https://github.com/ulises-jeremias/homebrew-tap)
[![PyPI](https://img.shields.io/pypi/v/agent-toolkit-cli?style=flat&label=PyPI&labelColor=1f2937&color=7c3aed&logo=pypi&logoColor=white)](https://pypi.org/project/agent-toolkit-cli/)
[![npm](https://img.shields.io/npm/v/agent-toolkit-cli?style=flat&label=npm&labelColor=1f2937&color=7c3aed&logo=npm&logoColor=white)](https://www.npmjs.com/package/agent-toolkit-cli)

</div>

**Epic:** [#469](https://github.com/ulises-jeremias/agent-toolkit/issues/469)  
**Machine Provisioning (L1):** [`ulises-jeremias/dotfiles`](https://github.com/ulises-jeremias/dotfiles) & [`HorneroOS`](https://github.com/HorneroOS) (superseding archived `ulises-jeremias/agentic-workstation`)

`ulises-jeremias/dotfiles` (and `HorneroOS`) is **L1** (machine provisioning). This repo is **L1.5** (capability distribution). Workstation provisioning MUST treat Agent Toolkit as a **CLI**, never as a Python library.

## MUST NOT

- `import agent_toolkit` (or any `agent_toolkit.*` module) from workstation code, chezmoi templates, or `dots-*` wrappers.
- Vendor skills/agents/loops into workstation (`home/dot_local/share/.../skills`). Catalog comes from `agent-toolkit install`.
- Assume PyInstaller, `python -m agent_toolkit`, or `agent-toolkit-py` is the product.

## Install channel preference

Bootstrap **prefers a platform-native adapter**, then falls back. Every path MUST end with the same CLI contract (`agent-toolkit install`, `doctor`, `inventory`).

| Order | Platform | Channel | Gate |
|------:|----------|---------|------|
| 1 | macOS | Homebrew `ulises-jeremias/homebrew-tap` `agent-toolkit` | Formula merged **and** a GitHub Release has V sha256 (homebrew-tap#5) |
| 1 | Arch Linux | AUR `agent-toolkit-bin` | PKGBUILD merged; Release has `agent-toolkit-linux-*` |
| 2 | Linux/macOS/Windows | GitHub Release floating binary + `SHA256SUMS` | Tag with ADR-018 assets |
| 3 | Any (chicken/egg) | `uv tool install --force agent-toolkit-cli` then `agent-toolkit install` | PyPI wheel that **execs the bundled V binary** (ADR-021), not Python as the product |
| 3 | Node environments | `npm i -g agent-toolkit-cli` | OIDC `publish-npm.yml` + platform optionalDependencies |

Until Homebrew/AUR consume a **real** V sha256, `uv tool install` remains the documented workstation default. That is still **canonical binary behavior** once ADR-021 wheels ship; it is not a Python-impl dependency.

## chezmoi / dots-* contract

Workstation owns these files (do not copy them here):

| Script / command | Allowed after cutover |
|------------------|------------------------|
| `run_once_after_50-install-agent-toolkit.sh.tmpl` | Install via the preference table, then `agent-toolkit install` |
| `run_onchange_45-install-ai-agents.sh.tmpl` | Same two steps + `dots-skills sync` |
| `dots-skills install-toolkit` | Channel install + `agent-toolkit install` |
| `dots-skills sync` | `agent-toolkit install` |
| `dots-skills list` | `agent-toolkit skills list` |
| `dots-skills check` / `dots-doctor` | `agent-toolkit doctor` (+ workstation-only tmux/herdr checks) |
| `dots-loop *` | `agent-toolkit loop *` |

LLM policy stays in workstation. Toolkit remains vendor-neutral.

## Rollback

Pin the previous `agent-toolkit-cli` version in the chezmoi script (`uv tool install agent-toolkit-cli==<ver>`) or pin the Homebrew/AUR package. Do not roll back by importing Python modules.

## Testing

Fresh VM/container: install via the highest available channel, then:

```bash
agent-toolkit --version
agent-toolkit doctor
agent-toolkit install
```

Channel selection and `dots-*` provisioning scripts live in `ulises-jeremias/dotfiles`, not this repo.
