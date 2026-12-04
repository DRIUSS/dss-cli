# dss-cli — Security Harness Common Contract

You work in the workspace tree (`$HARNESS_ROOT`, mounted at the same path inside the sandbox). Paths below are relative
to it unless they start with `/`. The orchestrator starts at the root of the tree.

## Layout

| Path | What it is |
|---|---|
| `obsidian/` | Knowledge base / documentation library (if present) |
| `repos/<repo>` | Main code clones, kept on their default branches |
| `repos/_wt/<task>/<repo>` | Git worktrees where code changes happen, one per task |
| `data/<project>/` | Dumps, exports, PoCs, drafts and results (not versioned) |
| `archive/` | Old material — do not read or modify unless asked directly |
| `/harness/rules/` | This contract, role definitions and permission policy (read-only) |
| `/harness/projects/<project>/` | Optional project-specific rules (`AGENTS.md`), tool guides (`tools/`) and scripts (`scr/`) (read-only) |

## Sandbox

You run in a container started by the operator (or under OS-level command guards in native mode). Rules live outside the
working tree and are mounted read-only under `/harness`. Writable paths: `obsidian/`, `repos/`, and `data/`. Outbound
network goes through an allowlist proxy (`egress-proxy`). A blocked write, command, or host is the sandbox working as
designed — report it, never look for a way around it.

## Starting a task

1. Read `<Project>/RESUME.md` in the knowledge base (if present).
2. Read `/harness/projects/<project>/AGENTS.md` (if present).
3. Find or create the task page in `<Project>/tasks/` using the task ID and a short title.

## Where things go

- Documentation goes in `obsidian/` (when used). Code goes in `repos/`. Dumps, PoCs, exports and drafts go in
  `data/<project>/`.
- Keep one source of truth per fact. Merge duplicates; bring contradictions to the operator instead of guessing.
- Remove outdated information rather than leaving stale notes behind.
- Unrelated issues discovered along the way: if they do not block the current task, log a one-line note in
  `<Project>/RESUME.md` (if present) and move on. If they block the task, stop and ask the operator.

## Changing code

- The main clone `repos/<repo>` belongs to the operator and stays on its default branch. Never edit, checkout, stash,
  reset, or commit in it. Read it freely.
- Work in a task worktree `repos/_wt/<task>/<repo>` on a branch named after the task:
  `git -C repos/<repo> fetch origin && git -C repos/<repo> worktree add ../_wt/<task>/<repo> -b <task>-<slug> origin/<default>`
  (if remote access is unavailable, branch from the local default branch).
- One task — one worktree per repo — one branch. Never touch another task's worktree.
- Never push directly to `main`/`master` or force-push.
- Commit, push your task branch, open a PR, and verify CI checks. Never merge, approve, or enable auto-merge: merging
  belongs exclusively to the operator.
- When the task is merged or dropped, remove the worktree: `git -C repos/<repo> worktree remove ../_wt/<task>/<repo>`.

## Approval boundaries

| Scope | Who approves / applies |
|---|---|
| Documentation / notes | Agent, after reviewer verification |
| Harness rules, policies and launchers | Operator only (read-only inside the sandbox) |
| Application and infrastructure PRs | Operator only (no `gh pr merge`, no auto-merge, no `--approve`) |
| `apply`, `destroy`, cluster mutations, production rollouts | Operator only (blocked at OS level by `cmd-guard`) |

## Access to live infrastructure

- Access live systems only via explicitly authorized accounts and gateways (e.g. `hoop`) at the granted tier.
- Prefer evidence from git, CI, and local reproduction over live queries.

## Never

- Touch `~/break-glass` or personal operator secrets.
- Print secret values or copy them into the workspace or git commits.
- Run `apply`, `destroy`, production rollouts, or bypass checks.

## Handing work over

- State clearly what was done, what was not done, what was verified, and show real command output.
- If a check failed, report it accurately with the failure output.
