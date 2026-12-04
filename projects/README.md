# Project-Specific Rules (Optional)

Mount your own per-project rules, tool guides, and helper scripts read-only at `/harness/projects` inside the sandbox.

Expected layout:

```text
projects/
└── <project>/
    ├── AGENTS.md     # Project-specific rules and conventions
    ├── tools/        # Tool descriptions (optional)
    └── scr/          # Helper scripts (optional)
```

To keep private project rules outside this OSS repository, set `PROJECTS_DIR` in your gitignored `config.env`
(for example `PROJECTS_DIR="$HOME/my-private-harness/projects"`).
