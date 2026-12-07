# Multi-Model Security Harness Architecture (`dss-cli`)

## 1. Overview

`dss-cli` runs **Gemini CLI** and **Claude Code** together inside a single hardened Docker sandbox (with an optional
native host runtime) so engineering and AppSec workflows can route each role to the best-suited model while enforcing
hard security boundaries at the container and OS levels.

## 2. Role Matrix

| Role | Default model | Backend | Context | Guardrails | Responsibility |
| --- | --- | --- | --- | --- | --- |
| `orchestrator` | `gemini-4-neon` | Interactive `gemini` | Main session | `cmd-guard`, `egress-proxy`, ro-rules | Operator interaction, decomposition, routing via `delegate` |
| `executor` | `opus` | `claude -p` (`delegate`) | Clean | `managed-settings.json` + `cmd-guard` | Code/IaC changes in `repos/_wt/<task>/<repo>` |
| `reviewer` | `opus` | `claude -p` (`delegate`) | Clean | `--disallowedTools Edit,Write,NotebookEdit` + `cmd-guard` | Read-only diff, test, and acceptance review |
| `poc-tester` | `gemini-4-neon` | `gemini -p` (`delegate`) | Clean | `cmd-guard`, `egress-proxy` | Verify AppSec findings, run PoCs, emit sanitized fix briefs |
| `security-reviewer` | `gemini-4-neon` | `gemini -p` (`delegate`) | Clean | `cmd-guard`, `egress-proxy` | Security audit of diffs + PoC re-run oracle after fixes |

Every worker model can be overridden per invocation with `delegate --model <model>` or via environment variables
(`HARNESS_EXECUTOR_MODEL`, `HARNESS_REVIEWER_MODEL`, `HARNESS_POC_MODEL`, `HARNESS_SECURITY_REVIEWER_MODEL`).

## 3. Worker Bridge (`delegate`) & Antigravity (`agy`) Integration

`delegate` (`/usr/local/bin/delegate`, Python 3 stdlib) supports two execution backends:

1. **Standard Backend (`HARNESS_BACKEND=standard`):**
   - `executor` & `reviewer` -> `claude -p` (under `managed-settings.json`).
   - `poc-tester` & `security-reviewer` -> `gemini -p` (under `cmd-guard`).
2. **Antigravity Backend (`HARNESS_BACKEND=agy` / `dss-cli --agy`):**
   - Routes workers through the host's authenticated `agy` CLI using an active **Google AI Ultra subscription**:
     - `executor` & `reviewer` -> `claude-opus-5-5-medium`
     - `poc-tester` & `security-reviewer` -> `gemini-4-neon-medium`
   - In Docker mode, communication passes through an isolated host Unix domain socket (`.run/agy.sock` -> `/run/harness/agy.sock`) via `bin/agy-bridge.py`. Host D-Bus and session keyrings never leak into the container, and **zero per-token API billing** is incurred.
   - In Native mode, `delegate` invokes host `agy` directly.

`delegate` (`/usr/local/bin/delegate`, Python 3 stdlib):

1. Reads the role prompt from `$HARNESS_RULES_DIR/agents/<role>.md` and strips YAML frontmatter.
2. Feeds prompts over `stdin` (`claude -p --append-system-prompt=...` or `gemini --yolo --skip-trust -p ""`) to avoid
   CLI argument parsing conflicts and `ARG_MAX` limits.
3. Enforces `--timeout` (default `600s`, exit code `124` on timeout) and propagates the worker's stdout/stderr/exit code.

## 4. Workflows

- **Flow 1 (Code / IaC):** `orchestrator` → `executor` (Claude) → `reviewer` (Claude) → `security-reviewer` (Gemini) when
  security triggers match.
- **Flow 2 (AppSec / Findings):** `orchestrator` → `poc-tester` (Gemini) → verdict (`CONFIRMED` / `FALSE_POSITIVE` /
  `NEEDS_ENV`) + PoC saved in `data/appsec/<task>/` + `Sanitized Fix Brief` (no payloads) → `executor` (Claude) →
  `security-reviewer` (Gemini) audits diff and re-runs the saved PoC as a verification oracle.
- **Fast-path:** direct edits by the orchestrator without `delegate` are permitted only when editing `obsidian/` or a
  trivial `<= 15`-line single-file change touching zero security triggers and introducing no new behavior.

## 5. Sandbox & OS-Level Enforcement

- **Container hardening:** `read_only: true`, `cap_drop: [ALL]`, `no-new-privileges:true`, isolated internal Docker
  network (`internal: true`), `NODE_USE_ENV_PROXY=1`.
- **Egress allowlist (`egress-proxy`):** default-deny (`FilterDefaultDeny Yes`, CONNECT restricted to ports `443` and
  `8443`). Tracked `egress-proxy/filter` allows only Claude, Gemini, and GitHub; local/private domains belong in
  gitignored `egress-proxy/filter.local`, merged into `.run/egress-filter` at startup. Localhost (`127.0.0.1`) inside
  the container works directly for local PoC harnesses.
- **OS-level `cmd-guard` + `gh-wrapper`:** original binaries (`tofu`, `terraform`, `terragrunt`, `kubectl`, `helm`,
  `git`) are moved to `/usr/local/lib/harness/real/` and symlinked at their original paths to
  `/usr/local/lib/harness/cmd-guard`. Forbidden mutations exit with code `126` regardless of which CLI or shell invoked
  them.
- **Freshness tracking:** image build writes `/etc/harness-versions.json`. `dss-cli` runs a cached 24h freshness check
  on launch and provides `dss-cli check-updates` and `dss-cli update`.
