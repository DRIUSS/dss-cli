# dss-cli

Multi-model security & engineering harness (**Gemini CLI + Claude Code**) running inside a hardened Docker sandbox with OS-level command guards (`cmd-guard`), allowlisted egress networking (`egress-proxy`), built-in AppSec/PoC tooling, and automatic package freshness checks.

## Key Features

- **Unified CLI (`dss-cli`):**
  - `dss-cli init` — interactive setup wizard (workspace path, optional registry image, hidden API key input with `chmod 600`);
  - `dss-cli config [--show]` — inspect or edit configuration and auth status (never prints secret values);
  - `dss-cli doctor [--native]` — full preflight + sandbox/environment self-test;
  - `dss-cli check-updates` / `dss-cli update` — checks installed sandbox tools and baked `nuclei-templates` against upstream releases (cached 24h check on launch with rebuild/pull prompt);
  - `dss-cli menu` — interactive runtime (`docker`/`native`) and mode (`sec-mod`/`claude-mod`) selector;
  - `dss-cli` — launches immediately using saved `config.env` defaults (or opens onboarding if not initialized).
- **Two Agent Modes (`mode`):**
  - **`sec-mod`** *(default)* — multi-model orchestration: interactive **Gemini CLI (`gemini-4-neon`)** orchestrator delegates clean-context workers via `delegate`:
    - `executor` / `reviewer` → **Claude Code (`opus`)** under `managed-settings.json` (`reviewer` has `Edit`/`Write`/`NotebookEdit` disabled);
    - `poc-tester` / `security-reviewer` → **Gemini CLI (`gemini-4-neon`)** for AppSec PoC reproduction and security audit, passing only sanitized engineering briefs to Claude.
  - **`claude-mod`** *(alias `--claude`)* — classic direct **Claude Code (`opus`)** session.
- **Two Runtimes (`runtime`):**
  - **`docker`** *(recommended)* — isolated container (`read_only: true`, `cap_drop: [ALL]`, `no-new-privileges`, `egress-proxy` allowlist, read-only rules, short-lived GitHub App token, `NODE_USE_ENV_PROXY=1`).
  - **`native`** — local host `gemini`/`claude` CLIs without Docker isolation, with `cmd-guard` and `delegate` active via `PATH`.
- **Antigravity (`agy`) / Google AI Ultra Integration (0 API Token Billing):**
  - Use `dss-cli --agy` or set `HARNESS_BACKEND="agy"` in `config.env`.
  - All LLM worker roles (`executor`, `reviewer`, `poc-tester`, `security-reviewer`) consume your **Google AI Ultra subscription** via the host `agy` binary (`gemini-4-neon-medium` and `claude-opus-5-5-medium`), bridging over an isolated Unix domain socket (`.run/agy.sock`) into the container with **zero per-token API billing**.
- **Flexible Auth (API & OAuth):**
  - **Gemini:** `GEMINI_API_KEY` (in `agent.env` or shell env).
  - **Claude:** `ANTHROPIC_API_KEY` (API) **or** Claude OAuth (`dss-cli --claude-mod` → `/login`).
- **OS-Level Policy Guard (`cmd-guard` + `gh-wrapper`):** blocks with exit code `126`:
  - `tofu` / `terraform` / `terragrunt` (`apply`, `destroy`, `run-all apply|destroy`)
  - `kubectl` (`apply`, `delete`, `patch`, `edit`, `scale`, `rollout`)
  - `helm` (`install`, `upgrade`, `uninstall`)
  - `git push` to `main`/`master` or with `--force`/`-f`/`+refspec`
  - `gh pr merge`, `gh pr review --approve`, `gh workflow run`, merge mutations via `gh api`
- **Built-in AppSec / PoC Toolset:** `nuclei` + baked read-only `/opt/nuclei-templates`, `katana`, `httpx`, `tlsx`, `ffuf`, `dalfox`, `nmap`, `lynis`, `sqlmap`, `schemathesis`, `bandit`, `pip-audit`, `trivy`, `semgrep`, `gitleaks`, `checkov`, `pyjwt`, `dig`, `nc`, `ss`, `curl`.

## Quick Start

1. Clone and install `~/.local/bin/dss-cli`:
   ```bash
   ./install.sh
   ```
2. Run initial setup:
   ```bash
   dss-cli init
   ```
3. Verify sandbox isolation, proxy, tools, and `cmd-guard`:
   ```bash
   dss-cli doctor
   ```
4. Start working (works identically in Kitty/tmux/Neovim and VS Code / JetBrains integrated terminal):
   ```bash
   dss-cli
   ```

## Local Overlays (Gitignored)

Keep private or work-specific configuration outside git:

- `config.env` — local paths (`HARNESS_ROOT`, `AGENT_ENV`, `GH_APP_DIR`, optional `PROJECTS_DIR`, optional `HARNESS_IMAGE`).
- `egress-proxy/filter.local` — extra allowlisted domains (see `egress-proxy/filter.local.example`), merged automatically into `.run/egress-filter` on launch without rebuilding the proxy image.

## CLI Reference

```bash
dss-cli                      # launch using config.env defaults (or onboarding wizard)
dss-cli menu                 # interactive runtime & mode selector
dss-cli init                 # setup wizard (paths, registry image, hidden API keys)
dss-cli config --show        # show effective config and auth status (no secret values)
dss-cli doctor               # preflight + full Docker sandbox self-test
dss-cli doctor --native      # preflight + native mode check
dss-cli check-updates        # check package & nuclei-templates freshness
dss-cli update               # rebuild with latest upstream tools (or pull registry image)
dss-cli --sec-mod            # Docker + Gemini orchestrator
dss-cli --claude-mod         # Docker + Claude Code
dss-cli --native --sec-mod   # host CLI mode without Docker
```

## Tests

```bash
python3 -m unittest discover -s tests -v
```

## Documentation

- `docs/architecture.md` — multi-model architecture, `delegate`, `cmd-guard`, egress allowlisting, and update tracking.
- `rules/AGENTS.md`, `rules/orchestrator.md`, `rules/agents/*.md` — agent contracts and role prompts.

## Base Image & Standalone Build

By default, `dss-cli` uses `BASE_IMAGE=dss-cli-base:latest` and automatically builds it from `image/Dockerfile.base` (Debian 12 + Node 22 + Claude Code + OpenTofu/Terraform/Terragrunt/kubectl/Helm/Trivy/Semgrep/Gitleaks/Checkov) on first run. If you maintain your own base image, set `BASE_IMAGE` in `config.env`.

## Authorized Use & Distribution Notice

- **Authorized testing only:** Security and AppSec tools bundled by the Dockerfile (`nuclei`, `nmap`, `sqlmap`, `dalfox`, `ffuf`, `katana`, `lynis`, etc.) must be used strictly against your own repositories, local test harnesses, or explicitly authorized targets. You are solely responsible for compliance with applicable laws and engagement rules.
- **Third-party licenses & image redistribution:** This repository's scripts, rules, and Dockerfiles are licensed under the MIT License (`LICENSE`). Do **not** publish prebuilt container images to public registries: built images contain proprietary third-party software (Claude Code CLI) and GPL/copyleft security tools (`nmap`, `lynis`, `sqlmap`, `ansible-core`). Build images locally or host them only in private registries in accordance with each vendor's license and Terms of Service.

## License

MIT — see [LICENSE](LICENSE).
