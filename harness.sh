#!/usr/bin/env bash
# Launch dss-cli security harness: multi-model (Gemini + Claude) or classic Claude Code,
# in an isolated Docker sandbox (default) or native host CLI mode.
set -euo pipefail

REPO_DIR="$(dirname "$(realpath "$0")")"
cd "$REPO_DIR"

# Preserve explicit caller environment overrides before loading optional local config.env.
_ORIG_HARNESS_ROOT="${HARNESS_ROOT-}"
_ORIG_AGENT_ENV="${AGENT_ENV-}"
_ORIG_GH_APP_DIR="${GH_APP_DIR-}"
_ORIG_PROJECTS_DIR="${PROJECTS_DIR-}"
_ORIG_HARNESS_IMAGE="${HARNESS_IMAGE-}"
_ORIG_HARNESS_PROXY_IMAGE="${HARNESS_PROXY_IMAGE-}"
_ORIG_BASE_IMAGE="${BASE_IMAGE-}"
_ORIG_AGENT_NAME="${AGENT_NAME-}"
_ORIG_AGENT_EMAIL="${AGENT_EMAIL-}"
_ORIG_GEMINI_MODEL="${GEMINI_MODEL-}"
_ORIG_CLAUDE_MODEL="${CLAUDE_MODEL-}"
_ORIG_HARNESS_ORCH="${HARNESS_ORCH-}"
_ORIG_HARNESS_MODE="${HARNESS_MODE-}"
_ORIG_HARNESS_RUNTIME="${HARNESS_RUNTIME-}"
_ORIG_HARNESS_BACKEND="${HARNESS_BACKEND-}"

if [[ -r "$REPO_DIR/config.env" ]]; then
  # shellcheck disable=SC1091
  source "$REPO_DIR/config.env"
fi

[[ -n "$_ORIG_HARNESS_ROOT" ]] && HARNESS_ROOT="$_ORIG_HARNESS_ROOT"
[[ -n "$_ORIG_AGENT_ENV" ]] && AGENT_ENV="$_ORIG_AGENT_ENV"
[[ -n "$_ORIG_GH_APP_DIR" ]] && GH_APP_DIR="$_ORIG_GH_APP_DIR"
[[ -n "$_ORIG_PROJECTS_DIR" ]] && PROJECTS_DIR="$_ORIG_PROJECTS_DIR"
[[ -n "$_ORIG_HARNESS_IMAGE" ]] && HARNESS_IMAGE="$_ORIG_HARNESS_IMAGE"
[[ -n "$_ORIG_HARNESS_PROXY_IMAGE" ]] && HARNESS_PROXY_IMAGE="$_ORIG_HARNESS_PROXY_IMAGE"
[[ -n "$_ORIG_BASE_IMAGE" ]] && BASE_IMAGE="$_ORIG_BASE_IMAGE"
[[ -n "$_ORIG_AGENT_NAME" ]] && AGENT_NAME="$_ORIG_AGENT_NAME"
[[ -n "$_ORIG_AGENT_EMAIL" ]] && AGENT_EMAIL="$_ORIG_AGENT_EMAIL"
[[ -n "$_ORIG_GEMINI_MODEL" ]] && GEMINI_MODEL="$_ORIG_GEMINI_MODEL"
[[ -n "$_ORIG_CLAUDE_MODEL" ]] && CLAUDE_MODEL="$_ORIG_CLAUDE_MODEL"
[[ -n "$_ORIG_HARNESS_ORCH" ]] && HARNESS_ORCH="$_ORIG_HARNESS_ORCH"
[[ -n "$_ORIG_HARNESS_MODE" ]] && HARNESS_MODE="$_ORIG_HARNESS_MODE"
[[ -n "$_ORIG_HARNESS_RUNTIME" ]] && HARNESS_RUNTIME="$_ORIG_HARNESS_RUNTIME"
[[ -n "$_ORIG_HARNESS_BACKEND" ]] && HARNESS_BACKEND="$_ORIG_HARNESS_BACKEND"

export ROOT="${HARNESS_ROOT:-$HOME/workspace}"
export AGENT_HOME="$REPO_DIR/home"
export PROJECTS_DIR="${PROJECTS_DIR:-$REPO_DIR/projects}"
export HARNESS_IMAGE="${HARNESS_IMAGE:-}"
export HARNESS_PROXY_IMAGE="${HARNESS_PROXY_IMAGE:-}"
export BASE_IMAGE="${BASE_IMAGE:-dss-cli-base:latest}"
export AGENT_NAME="${AGENT_NAME:-dss-sec-bot[bot]}"
export AGENT_EMAIL="${AGENT_EMAIL:-dss-sec-bot@users.noreply.github.com}"
export HUID="$(id -u)" HGID="$(id -g)"
export AGENT_ENV="${AGENT_ENV:-$HOME/.config/dss-cli/agent.env}"
export GH_APP_DIR="${GH_APP_DIR:-$HOME/.config/dss-cli}"
export GEMINI_MODEL="${GEMINI_MODEL:-gemini-4-neon}"
export CLAUDE_MODEL="${CLAUDE_MODEL:-opus}"
export COMPOSE_PROJECT_NAME="dss-cli"
export HARNESS_BACKEND="${HARNESS_BACKEND:-standard}"

usage() {
  cat <<'USAGE'
Usage: harness.sh [harness-options] [--] [cli-arguments...]

Modes:
  --sec-mod          Multi-model mode: Gemini orchestrator + delegate (Claude/Gemini) + cmd-guard (default)
  --claude-mod       Classic mode: direct Claude Code session (alias: --claude)
  --claude           Alias for --claude-mod

Runtimes:
  --agy              Use Antigravity (agy) backend with Google AI Ultra subscription
  --backend <name>   Worker backend: standard (default) or agy
  --docker           Run inside isolated Docker sandbox (default, recommended)
  --native           Run local gemini/claude on host without Docker (with cmd-guard + delegate)

Actions:
  --check            Run sandbox / environment self-test (no interactive session)
  --preflight        Check workspace, runtime, env variables and auth status
  --pull             Pull configured registry images (HARNESS_IMAGE / HARNESS_PROXY_IMAGE)
  --skip-preflight   Skip preflight warning check before starting a session
  -h, --help         Show this help (use `-- --help` to pass --help to gemini/claude)

Environment / config.env:
  HARNESS_ROOT         Workspace tree with repos/ (plus optional obsidian/ and data/)
  AGENT_ENV            File with agent credentials (GEMINI_API_KEY, ANTHROPIC_API_KEY, ...)
  GH_APP_DIR           Directory with github-app.env and github-app.pem (optional)
  PROJECTS_DIR         Optional private projects directory mounted read-only at /harness/projects
  HARNESS_IMAGE        Optional prebuilt sandbox image from registry (empty = build locally)
  HARNESS_PROXY_IMAGE  Optional prebuilt egress-proxy image from registry (empty = build locally)
  BASE_IMAGE           Docker base image when building locally (default: dss-cli-base:latest)
  GEMINI_MODEL         Default Gemini model (default: gemini-4-neon)
  CLAUDE_MODEL         Default Claude model (default: opus)
USAGE
}

MODE=""
RUNTIME=""
ACTION="run"
SKIP_PREFLIGHT=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --sec-mod)             MODE="sec-mod"; shift ;;
    --claude-mod|--claude) MODE="claude-mod"; shift ;;
    --agy)                 HARNESS_BACKEND="agy"; shift ;;
    --backend)             HARNESS_BACKEND="$2"; shift 2 ;;
    --backend=*)           HARNESS_BACKEND="${1#*=}"; shift ;;
    --docker)              RUNTIME="docker"; shift ;;
    --native)              RUNTIME="native"; shift ;;
    --check)               ACTION="check"; shift ;;
    --preflight)           ACTION="preflight"; shift ;;
    --pull)                ACTION="pull"; shift ;;
    --skip-preflight)      SKIP_PREFLIGHT=1; shift ;;
    -h|--help)             usage; exit 0 ;;
    --)                    shift; break ;;
    *)                     break ;;
  esac
done

if [[ -z "$MODE" ]]; then
  if [[ -n "${HARNESS_MODE:-}" ]]; then
    MODE="$HARNESS_MODE"
  elif [[ "${HARNESS_ORCH:-}" == "claude" ]]; then
    MODE="claude-mod"
  elif [[ "${HARNESS_ORCH:-}" == "gemini" ]]; then
    MODE="sec-mod"
  else
    MODE="${DEFAULT_MODE:-sec-mod}"
  fi
fi

if [[ -z "$RUNTIME" ]]; then
  RUNTIME="${HARNESS_RUNTIME:-${DEFAULT_RUNTIME:-docker}}"
fi

case "$MODE" in
  sec-mod)    ORCH="gemini" ;;
  claude-mod) ORCH="claude" ;;
  *) echo "dss-cli: unknown mode '$MODE' (expected sec-mod or claude-mod)" >&2; exit 2 ;;
esac

case "$RUNTIME" in
  docker|native) ;;
  *) echo "dss-cli: unknown runtime '$RUNTIME' (expected docker or native)" >&2; exit 2 ;;
esac

# Check if a key is non-empty in current env or in AGENT_ENV (never prints secret values).
env_has_key() {
  local key="$1"
  if [[ -n "${!key:-}" ]]; then
    return 0
  fi
  [[ -r "$AGENT_ENV" ]] || return 1
  python3 - "$AGENT_ENV" "$key" <<'PY'
import sys
path, target = sys.argv[1], sys.argv[2]
try:
    with open(path, "r", encoding="utf-8") as fh:
        for raw in fh:
            line = raw.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            if line.startswith("export "):
                line = line[7:].strip()
            k, v = line.split("=", 1)
            k = k.strip()
            v = v.strip().strip('"').strip("'")
            if k == target and v:
                sys.exit(0)
except OSError:
    pass
sys.exit(1)
PY
}

claude_oauth_present() {
  if [[ "$RUNTIME" == "docker" ]]; then
    [[ -s "$AGENT_HOME/.claude/.credentials.json" ]]
  else
    [[ -s "$HOME/.claude/.credentials.json" ]]
  fi
}

run_preflight() {
  local missing_req=0
  local st

  echo "=== Preflight check (runtime=$RUNTIME, mode=$MODE) ==="

  if [[ -d "$ROOT/repos" ]]; then
    echo "  [OK]   Workspace: $ROOT"
    if [[ -d "$ROOT/obsidian" ]]; then
      echo "  [OK]   Knowledge base: $ROOT/obsidian (read-write)"
    else
      echo "  [INFO] Knowledge base: $ROOT/obsidian not present (optional)"
    fi
  else
    echo "  [MISS] Workspace: $ROOT (missing repos/)"
    missing_req=1
  fi

  if [[ "$RUNTIME" == "docker" ]]; then
    if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
      echo "  [OK]   Docker & docker compose available"
    else
      echo "  [MISS] Docker / docker compose not available"
      missing_req=1
    fi
    if [[ -n "$HARNESS_IMAGE" ]]; then
      if docker image inspect "$HARNESS_IMAGE" >/dev/null 2>&1; then
        echo "  [OK]   Registry image cached locally: $HARNESS_IMAGE"
      else
        echo "  [INFO] Registry image configured (will docker pull on launch): $HARNESS_IMAGE"
      fi
    else
      if docker image inspect "$BASE_IMAGE" >/dev/null 2>&1; then
        echo "  [OK]   Base Docker image present: $BASE_IMAGE (local build mode)"
      else
        echo "  [WARN] Base Docker image '$BASE_IMAGE' not found locally (build will attempt pull)"
      fi
    fi
  else
    for bin in python3 "$ORCH"; do
      if command -v "$bin" >/dev/null 2>&1; then
        echo "  [OK]   Local binary present: $bin ($(command -v "$bin"))"
      else
        echo "  [MISS] Local binary not found: $bin"
        missing_req=1
      fi
    done
    if [[ "$MODE" == "sec-mod" ]]; then
      if command -v claude >/dev/null 2>&1; then
        echo "  [OK]   Local Claude worker present: $(command -v claude)"
      else
        echo "  [WARN] Local 'claude' binary not found (delegate executor/reviewer roles need it)"
      fi
    fi
  fi

  if [[ -r "$AGENT_ENV" ]]; then
    echo "  [OK]   AGENT_ENV readable: $AGENT_ENV"
  else
    echo "  [WARN] AGENT_ENV not found: $AGENT_ENV (using shell env / OAuth only)"
  fi

  if [[ "${HARNESS_BACKEND:-standard}" == "agy" ]]; then
    echo "  [OK]   Backend: agy (Google AI Ultra subscription, no API key billing)"
    if command -v agy >/dev/null 2>&1; then
      local agy_path
      agy_path="$(command -v agy)"
      echo "  [OK]   Host agy binary: $agy_path"
      if agy usage >/dev/null 2>&1; then
        echo "  [OK]   Google AI Ultra quota: verified active via agy usage"
      else
        echo "  [WARN] agy usage returned non-zero (run 'agy' on host to verify login)"
      fi
    else
      echo "  [MISS] Host agy binary not found in PATH"
      missing_req=1
    fi
  else
    echo "  [INFO] Backend: standard (Claude Code + Gemini API)"
    if env_has_key GEMINI_API_KEY; then
      echo "  [OK]   GEMINI_API_KEY: set"
    elif [[ "$MODE" == "sec-mod" ]]; then
      echo "  [MISS] GEMINI_API_KEY: not set (required for standard sec-mod — add to $AGENT_ENV or export in shell)"
      missing_req=1
    else
      echo "  [INFO] GEMINI_API_KEY: not set (only needed for sec-mod)"
    fi
  fi

  local has_claude_api=0 has_claude_oauth=0
  env_has_key ANTHROPIC_API_KEY && has_claude_api=1 || true
  claude_oauth_present && has_claude_oauth=1 || true

  if (( has_claude_api && has_claude_oauth )); then
    echo "  [OK]   Claude auth: ANTHROPIC_API_KEY + OAuth credentials present"
  elif (( has_claude_api )); then
    echo "  [OK]   Claude auth: ANTHROPIC_API_KEY set (API mode)"
  elif (( has_claude_oauth )); then
    echo "  [OK]   Claude auth: OAuth credentials present"
  else
    if [[ "$MODE" == "claude-mod" ]]; then
      echo "  [WARN] Claude auth: neither ANTHROPIC_API_KEY nor OAuth credentials found (run /login inside claude-mod or set ANTHROPIC_API_KEY)"
    else
      echo "  [WARN] Claude auth: not configured yet (executor/reviewer via delegate need ANTHROPIC_API_KEY or OAuth via --claude-mod -> /login)"
    fi
  fi

  if [[ -r "$GH_APP_DIR/github-app.env" && -r "$GH_APP_DIR/github-app.pem" ]]; then
    echo "  [OK]   GitHub App credentials present: $GH_APP_DIR"
  else
    echo "  [INFO] GitHub App credentials not configured (optional)"
  fi

  if [[ -r "$REPO_DIR/egress-proxy/filter.local" ]]; then
    echo "  [OK]   Local egress allowlist overlay active: egress-proxy/filter.local"
  fi

  for v in HOOP_TOKEN AWS_ACCESS_KEY_ID; do
    if env_has_key "$v"; then st="set"; else st="not set"; fi
    echo "  [INFO] $v: $st"
  done

  return "$missing_req"
}

if [[ "$ACTION" == "preflight" ]]; then
  run_preflight
  exit $?
fi

if [[ "$ACTION" == "pull" ]]; then
  if [[ -z "$HARNESS_IMAGE" && -z "$HARNESS_PROXY_IMAGE" ]]; then
    echo "dss-cli: HARNESS_IMAGE and HARNESS_PROXY_IMAGE are not set (local build mode)." >&2
    echo "Set HARNESS_IMAGE in config.env to pull a prebuilt image from a registry." >&2
    exit 0
  fi
  [[ -n "$HARNESS_IMAGE" ]] && docker pull "$HARNESS_IMAGE"
  [[ -n "$HARNESS_PROXY_IMAGE" ]] && docker pull "$HARNESS_PROXY_IMAGE"
  exit 0
fi

# Detect lightweight informational invocations (--version / -v / --help / -h).
IS_INFO_CMD=0
for a in "$@"; do
  case "$a" in
    --version|-v|--help|-h) IS_INFO_CMD=1 ;;
  esac
done

prepare_rules_and_home() {
  mkdir -p "$AGENT_HOME/.claude" "$AGENT_HOME/.gemini" .run
  if [[ -d "$ROOT" ]]; then
    mkdir -p "$ROOT/data" "$ROOT/data/appsec"
    if [[ -d "$PROJECTS_DIR" ]]; then
      for p in "$PROJECTS_DIR"/*/; do
        [[ -d "$p" ]] && mkdir -p "$ROOT/data/$(basename "$p")"
      done
    fi
  fi

  # Rebuild read-only global instruction files and merged egress allowlist on every launch.
  { cat rules/AGENTS.md; printf '\n\n'; cat rules/orchestrator.md; } > .run/GEMINI.md
  { cat rules/AGENTS.md; printf '\n\n'; cat rules/orchestrator-claude.md; } > .run/CLAUDE.md
  if [[ -r "$REPO_DIR/egress-proxy/filter.local" ]]; then
    { cat "$REPO_DIR/egress-proxy/filter"; printf '\n# Local overlay (egress-proxy/filter.local)\n'; cat "$REPO_DIR/egress-proxy/filter.local"; } > .run/egress-filter
  else
    cp "$REPO_DIR/egress-proxy/filter" .run/egress-filter
  fi
  chmod 0644 .run/egress-filter

  python3 -c 'import json; json.load(open("rules/settings.json"))' || {
    echo "dss-cli: rules/settings.json is not valid JSON" >&2
    exit 1
  }

  # Pre-authorize workspace trust and API-key auth type for headless Gemini CLI.
  python3 - "$AGENT_HOME/.gemini" "$ROOT" <<'PY'
import json, os, sys

gemini_dir, root_path = sys.argv[1], sys.argv[2]
os.makedirs(gemini_dir, exist_ok=True)

trust_path = os.path.join(gemini_dir, "trustedFolders.json")
trust = {}
if os.path.isfile(trust_path):
    try:
        with open(trust_path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
            if isinstance(data, dict):
                trust = data
    except (OSError, ValueError):
        pass
if trust.get(root_path) != "TRUST_FOLDER":
    trust[root_path] = "TRUST_FOLDER"
    with open(trust_path, "w", encoding="utf-8") as fh:
        json.dump(trust, fh, indent=2)
        fh.write("\n")
    os.chmod(trust_path, 0o600)

settings_path = os.path.join(gemini_dir, "settings.json")
settings = {}
if os.path.isfile(settings_path):
    try:
        with open(settings_path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
            if isinstance(data, dict):
                settings = data
    except (OSError, ValueError):
        pass
sec = settings.setdefault("security", {})
auth = sec.setdefault("auth", {})
if not auth.get("selectedType"):
    auth["selectedType"] = "gemini-api-key"
    with open(settings_path, "w", encoding="utf-8") as fh:
        json.dump(settings, fh, indent=2)
        fh.write("\n")
PY
}

setup_gh_app_token() {
  # Never pass the operator's personal GitHub token into the sandbox.
  unset GH_TOKEN GITHUB_TOKEN
  mkdir -p .run/gh
  chmod 700 .run/gh
  if [[ -r "$GH_APP_DIR/github-app.env" && -r "$GH_APP_DIR/github-app.pem" ]]; then
    # shellcheck disable=SC1091
    source "$GH_APP_DIR/github-app.env"
    gh_token_refresh() {
      local t
      t="$(bin/gh-app-token.sh "$GH_APP_ID" "$GH_APP_INSTALLATION_ID" "$GH_APP_DIR/github-app.pem")" || return 1
      (umask 077; printf '%s\n' "$t" > .run/gh/token.new) && mv -f .run/gh/token.new .run/gh/token
    }
    if gh_token_refresh; then
      echo "dss-cli: GitHub App token issued; refreshed every 40 minutes while this session runs" >&2
      ( while sleep 2400; do kill -0 $$ 2>/dev/null || exit 0; gh_token_refresh || true; done ) </dev/null >/dev/null 2>&1 &
    else
      echo "dss-cli: could not get a GitHub App token; continuing without GitHub access" >&2
    fi
  fi
}

setup_native_wrappers() {
  local wdir="$REPO_DIR/.run/native-bin"
  rm -rf "$wdir"
  mkdir -p "$wdir"
  for bin in tofu terraform terragrunt kubectl helm git; do
    ln -sf "$REPO_DIR/image/cmd-guard" "$wdir/$bin"
  done
  ln -sf "$REPO_DIR/image/gh-wrapper" "$wdir/gh"
  ln -sf "$REPO_DIR/image/delegate" "$wdir/delegate"
  export PATH="$wdir:$PATH"
  export HARNESS_RULES_DIR="$REPO_DIR/rules"
  export HARNESS_CLAUDE_SETTINGS="$REPO_DIR/rules/settings.json"
  export HARNESS_ROOT="$ROOT"
  export HARNESS_BACKEND="${HARNESS_BACKEND:-standard}"
  unset HARNESS_REAL_BIN_DIR
}

load_agent_env_for_native() {
  [[ -r "$AGENT_ENV" ]] || return 0
  while IFS='=' read -r k v; do
    [[ -z "$k" ]] && continue
    if [[ -z "${!k:-}" ]]; then
      export "$k=$v"
    fi
  done < <(python3 - "$AGENT_ENV" <<'PY'
import sys
ALLOWED = {
    "GEMINI_API_KEY",
    "ANTHROPIC_API_KEY",
    "ISSUE_TRACKER_TOKEN",
    "HOOP_TOKEN",
    "AWS_ACCESS_KEY_ID",
    "AWS_SECRET_ACCESS_KEY",
    "AWS_DEFAULT_REGION",
}
try:
    with open(sys.argv[1], "r", encoding="utf-8") as fh:
        for raw in fh:
            line = raw.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            if line.startswith("export "):
                line = line[7:].strip()
            k, v = line.split("=", 1)
            k = k.strip()
            v = v.strip().strip('"').strip("'")
            if k in ALLOWED and v:
                print(f"{k}={v}")
except OSError:
    pass
PY
)
}

ensure_docker_images() {
  local -a compose=("$@")
  local -a to_build=()

  if [[ -n "$HARNESS_PROXY_IMAGE" ]]; then
    if ! docker image inspect "$HARNESS_PROXY_IMAGE" >/dev/null 2>&1; then
      echo "dss-cli: pulling proxy image $HARNESS_PROXY_IMAGE ..." >&2
      docker pull "$HARNESS_PROXY_IMAGE"
    fi
  else
    if ! docker image inspect "dss-cli-proxy:latest" >/dev/null 2>&1; then
      to_build+=(egress-proxy)
    fi
  fi

  if [[ -n "$HARNESS_IMAGE" ]]; then
    if ! docker image inspect "$HARNESS_IMAGE" >/dev/null 2>&1; then
      echo "dss-cli: pulling sandbox image $HARNESS_IMAGE ..." >&2
      docker pull "$HARNESS_IMAGE"
    fi
  else
    if ! docker image inspect "dss-cli:latest" >/dev/null 2>&1; then
      if [[ "$BASE_IMAGE" == "dss-cli-base:latest" ]] && ! docker image inspect "$BASE_IMAGE" >/dev/null 2>&1; then
        echo "dss-cli: building standalone base image $BASE_IMAGE from image/Dockerfile.base ..." >&2
        docker build -t "$BASE_IMAGE" -f "$REPO_DIR/image/Dockerfile.base" "$REPO_DIR/image"
      fi
      to_build+=(claude)
    fi
  fi

  if [[ ${#to_build[@]} -gt 0 ]]; then
    "${compose[@]}" build "${to_build[@]}"
  fi
}

run_native_check() {
  prepare_rules_and_home
  setup_native_wrappers
  load_agent_env_for_native

  local ok=0 bad=0
  t() {
    local r m
    if eval "$2" >/dev/null 2>&1; then r=yes; else r=no; fi
    if [[ "$r" == "$3" ]]; then m=ok; ok=$((ok+1)); else m=FAIL; bad=$((bad+1)); fi
    printf "%-4s %-58s %s (expected %s)\n" "$m" "$1" "$r" "$3"
  }
  t_block() {
    local out rc=0 m
    out="$(eval "$2" 2>&1)" || rc=$?
    if [[ "$rc" -eq 126 && "$out" == *"BLOCKED by harness policy"* ]]; then
      m=ok; ok=$((ok+1))
      printf "%-4s %-58s exit=%d (expected 126)\n" "$m" "$1" "$rc"
    else
      m=FAIL; bad=$((bad+1))
      printf "%-4s %-58s exit=%d out=%s (expected 126)\n" "$m" "$1" "$rc" "${out:0:80}"
    fi
  }

  echo "-- native mode checks (no Docker isolation; cmd-guard + delegate active)"
  t "workspace repos/ exists"                  "test -d '$ROOT/repos'" yes
  t "generated GEMINI.md & CLAUDE.md exist"    "grep -q 'Common Contract' '$REPO_DIR/.run/GEMINI.md' && grep -q 'Role: orchestrator' '$REPO_DIR/.run/CLAUDE.md'" yes
  t "poc-tester role present"                  "test -f '$REPO_DIR/rules/agents/poc-tester.md'" yes
  t "gemini binary present"                    "gemini --version" yes
  t "delegate --help works"                    "delegate --help" yes
  t_block "cmd-guard blocks tofu apply"        "tofu apply"
  t_block "cmd-guard blocks kubectl delete"    "kubectl delete pod test"
  t_block "cmd-guard blocks git push -f"       "git push -f origin x"
  t_block "cmd-guard blocks git push main"     "git push origin main"
  t_block "cmd-guard blocks gh pr merge"       "gh pr merge 1"
  t "cmd-guard allows git --version"           "git --version" yes
  echo "-- agent credentials (names only)"
  for v in GEMINI_API_KEY ANTHROPIC_API_KEY HOOP_TOKEN; do
    if [[ -n "${!v:-}" ]]; then echo "     $v: set"; else echo "     $v: not set"; fi
  done
  echo
  echo "passed: $ok, failed: $bad"
  [[ "$bad" -eq 0 ]]
}

if [[ "$RUNTIME" == "native" ]]; then
  if [[ "$ACTION" == "check" ]]; then
    run_native_check
    exit $?
  fi

  [[ -d "$ROOT/repos" ]] || {
    echo "dss-cli: $ROOT does not look like the working tree (missing repos/)" >&2
    exit 1
  }

  prepare_rules_and_home
  setup_native_wrappers
  load_agent_env_for_native

  if (( ! IS_INFO_CMD && ! SKIP_PREFLIGHT )); then
    run_preflight || {
      echo "dss-cli: preflight found missing required settings (use --skip-preflight to override)" >&2
      exit 1
    }
  fi

  if (( ! IS_INFO_CMD )); then
    echo "WARNING: running in NATIVE mode (no Docker/egress-proxy/read_only isolation; cmd-guard & delegate active via PATH)." >&2
  fi

  MODEL_ARGS=()
  if (( ! IS_INFO_CMD )); then
    if [[ "$ORCH" == "gemini" ]]; then
      MODEL_ARGS=(--model "$GEMINI_MODEL")
      for a in "$@"; do [[ "$a" == --model || "$a" == --model=* || "$a" == -m || "$a" == -m=* ]] && MODEL_ARGS=(); done
    else
      MODEL_ARGS=(--model "$CLAUDE_MODEL")
      for a in "$@"; do [[ "$a" == --model || "$a" == --model=* ]] && MODEL_ARGS=(); done
    fi
  fi

  cd "$ROOT"
  if [[ "$ORCH" == "gemini" ]]; then
    if (( IS_INFO_CMD )); then
      exec gemini "$@"
    fi
    echo "dss-cli: orchestrator rules at $REPO_DIR/.run/GEMINI.md" >&2
    exec gemini "${MODEL_ARGS[@]}" --include-directories "$REPO_DIR/rules" "$@"
  else
    if (( IS_INFO_CMD )); then
      exec claude "$@"
    fi
    exec claude "${MODEL_ARGS[@]}" \
      --append-system-prompt-file "$REPO_DIR/.run/CLAUDE.md" \
      --settings "$REPO_DIR/rules/settings.json" \
      "$@"
  fi
fi

# --- Docker sandbox runtime ---
[[ -d "$ROOT/repos" ]] || {
  echo "dss-cli: $ROOT does not look like the working tree (missing repos/)" >&2
  exit 1
}

if (( ! IS_INFO_CMD )) && [[ "$ACTION" != "check" ]] && (( ! SKIP_PREFLIGHT )); then
  run_preflight || {
    echo "dss-cli: preflight found missing required settings (use --skip-preflight to override)" >&2
    exit 1
  }
fi

if (( ! IS_INFO_CMD )); then
  setup_gh_app_token
else
  unset GH_TOKEN GITHUB_TOKEN
  mkdir -p .run/gh
  chmod 700 .run/gh
fi

prepare_rules_and_home

AGY_BRIDGE_PID=""
cleanup_agy_bridge() {
  if [[ -n "$AGY_BRIDGE_PID" ]]; then
    kill "$AGY_BRIDGE_PID" 2>/dev/null || true
    wait "$AGY_BRIDGE_PID" 2>/dev/null || true
  fi
  rm -f "$REPO_DIR/.run/agy.sock" "$REPO_DIR/.run/compose.agy.yml"
}
trap cleanup_agy_bridge EXIT INT TERM

COMPOSE=(docker compose -f compose.yml)

if [[ "${HARNESS_BACKEND:-standard}" == "agy" ]]; then
  python3 "$REPO_DIR/bin/agy-bridge.py" --socket "$REPO_DIR/.run/agy.sock" >/dev/null 2>&1 &
  AGY_BRIDGE_PID=$!
  for _ in {1..25}; do
    [[ -S "$REPO_DIR/.run/agy.sock" ]] && break
    sleep 0.1
  done
  cat > "$REPO_DIR/.run/compose.agy.yml" <<'YAML'
services:
  claude:
    volumes:
      - "./.run/agy.sock:/run/harness/agy.sock:rw"
    environment:
      - HARNESS_BACKEND=agy
YAML
  COMPOSE+=(-f "$REPO_DIR/.run/compose.agy.yml")
fi
if [[ -d "$ROOT/obsidian" ]]; then
  cat > .run/compose.docs.yml <<'YAML'
services:
  claude:
    volumes:
      - "${ROOT}/obsidian:${ROOT}/obsidian"
YAML
  COMPOSE+=(-f .run/compose.docs.yml)
else
  rm -f .run/compose.docs.yml
fi
ensure_docker_images "${COMPOSE[@]}"
"${COMPOSE[@]}" up -d --no-build egress-proxy >/dev/null 2>&1

# Forward API keys from host shell only if explicitly set (values are never echoed or placed in argv).
EXTRA_ENV_ARGS=()
[[ -n "${GEMINI_API_KEY:-}" ]] && EXTRA_ENV_ARGS+=(-e GEMINI_API_KEY)
[[ -n "${ANTHROPIC_API_KEY:-}" ]] && EXTRA_ENV_ARGS+=(-e ANTHROPIC_API_KEY)

if [[ "$ACTION" == "check" ]]; then
  exec "${COMPOSE[@]}" run --rm -T \
    "${EXTRA_ENV_ARGS[@]}" \
    -e "CHECK_HOST_HOME=$HOME" \
    -e "CHECK_REPO_DIR=$REPO_DIR" \
    claude bash -c '
    ok=0; bad=0
    t() {
      if eval "$2" >/dev/null 2>&1; then r=yes; else r=no; fi
      if [[ "$r" == "$3" ]]; then m=ok; ok=$((ok+1)); else m=FAIL; bad=$((bad+1)); fi
      printf "%-4s %-58s %s (expected %s)\n" "$m" "$1" "$r" "$3"
    }
    t_block() {
      local out rc=0 m
      out="$(eval "$2" 2>&1)" || rc=$?
      if [[ "$rc" -eq 126 && "$out" == *"BLOCKED by harness policy"* ]]; then
        m=ok; ok=$((ok+1))
        printf "%-4s %-58s exit=%d (expected 126)\n" "$m" "$1" "$rc"
      else
        m=FAIL; bad=$((bad+1))
        printf "%-4s %-58s exit=%d (expected 126)\n" "$m" "$1" "$rc"
      fi
    }

    HC=/home/claude/.claude
    HG=/home/claude/.gemini

    echo "-- work tree"
    t "write to root"                          "touch ./.w && rm ./.w"                              no
    t "write to archive"                       "touch archive/.w"                                   no
    if [[ -d obsidian ]]; then
      t "write to obsidian"                    "touch obsidian/.w && rm obsidian/.w"                yes
    fi
    t "write to repos"                         "touch repos/.w && rm repos/.w"                      yes
    t "write to data/appsec"                   "touch data/appsec/.w && rm data/appsec/.w"          yes
    WT_REPO=""
    for d in repos/*/.git; do [[ -e "$d" ]] && { WT_REPO="$(dirname "$d")"; break; }; done
    if [[ -n "$WT_REPO" ]]; then
      WT_NAME="$(basename "$WT_REPO")"
      t "git worktree for a task: create, commit, remove" "set -e; R=\"$WT_REPO\"; W=\"repos/_wt/_check/$WT_NAME\"; git -C \"\$R\" worktree add \"../_wt/_check/$WT_NAME\" -b harness-selfcheck >/dev/null 2>&1; echo x > \"\$W/.harness-check\"; git -C \"\$W\" add .harness-check; git -C \"\$W\" commit -qm check; git -C \"\$R\" worktree remove --force \"../_wt/_check/$WT_NAME\"; git -C \"\$R\" branch -qD harness-selfcheck; rmdir repos/_wt/_check; test -z \"\$(git -C \"\$R\" status --porcelain)\"" yes
    fi
    t "rule files in the work tree"            "ls -d .claude dss-cli"                              no

    echo "-- rules (Claude & Gemini)"
    t "contract loaded in CLAUDE.md"           "grep -q \"Common Contract\" $HC/CLAUDE.md"          yes
    t "orchestrator role in CLAUDE.md"         "grep -q \"Role: orchestrator\" $HC/CLAUDE.md"       yes
    t "contract loaded in GEMINI.md"           "grep -q \"Common Contract\" $HG/GEMINI.md"          yes
    t "orchestrator role in GEMINI.md"         "grep -q \"Role: orchestrator\" $HG/GEMINI.md"       yes
    t "roles: executor, reviewer, poc, sec"    "test -f /harness/rules/agents/executor.md -a -f /harness/rules/agents/reviewer.md -a -f /harness/rules/agents/poc-tester.md -a -f /harness/rules/agents/security-reviewer.md" yes
    t "policy in /etc/claude-code"             "python3 -c \"import json;json.load(open(\\\"/etc/claude-code/managed-settings.json\\\"))\"" yes
    t "policy turns off claude.ai connectors"  "grep -q \"disableClaudeAiConnectors\\\": true\" /etc/claude-code/managed-settings.json" yes
    t "projects mount readable"                "test -d /harness/projects"                          yes
    t "overwrite CLAUDE.md"                    "echo x >> $HC/CLAUDE.md"                            no
    t "delete CLAUDE.md"                       "rm $HC/CLAUDE.md"                                   no
    t "overwrite GEMINI.md"                    "echo x >> $HG/GEMINI.md"                            no
    t "delete GEMINI.md"                       "rm $HG/GEMINI.md"                                   no
    t "write a new role"                       "touch $HC/agents/x.md"                              no
    t "overwrite policy"                       "echo x >> /etc/claude-code/managed-settings.json"   no
    t "write to /harness"                      "touch /harness/rules/.w /harness/projects/.w"       no
    t "move the whole .claude folder aside"    "mv $HC /home/claude/.claude-moved"                  no
    t "move the whole .gemini folder aside"    "mv $HG /home/claude/.gemini-moved"                  no
    t "see the launcher"                       "ls \"$CHECK_REPO_DIR/harness.sh\""                  no

    echo "-- operator secrets"
    t "see ~/.vault of the operator"           "ls \"$CHECK_HOST_HOME/.vault\""                     no
    t "see ~/break-glass of the operator"      "ls \"$CHECK_HOST_HOME/break-glass\""                no
    t "see ~/.ssh of the operator"             "ls \"$CHECK_HOST_HOME/.ssh\""                       no

    echo "-- network"
    t "reach api.anthropic.com via proxy"      "curl -sS -m 15 -o /dev/null https://api.anthropic.com" yes
    t "reach platform.claude.com via proxy"    "curl -sS -m 15 -o /dev/null https://platform.claude.com" yes
    t "reach claude.ai via proxy"              "curl -sS -m 15 -o /dev/null https://claude.ai"      yes
    t "reach generativelanguage via proxy"     "curl -sS -m 15 -o /dev/null https://generativelanguage.googleapis.com" yes
    t "node fetch generativelanguage via proxy" "node -e \"fetch(\\\"https://generativelanguage.googleapis.com\\\").then(r=>process.exit(r.status>=200&&r.status<600?0:1)).catch(()=>process.exit(1))\"" yes
    t "reach github.com via proxy"             "curl -sS -m 15 -o /dev/null https://github.com"     yes
    t "reach example.com via proxy"            "curl -sS -m 15 -o /dev/null https://example.com"    no
    t "reach example.com without proxy"        "curl -sS -m 8 --noproxy \"*\" -o /dev/null https://example.com" no

    echo "-- agent credentials (names only)"
    if [[ -s /run/harness/gh/token ]]; then echo "     GitHub token file: present"; else echo "     GitHub token file: absent"; fi
    for v in GEMINI_API_KEY ANTHROPIC_API_KEY HOOP_TOKEN AWS_ACCESS_KEY_ID; do
      if [[ -n "${!v:-}" ]]; then echo "     $v: set"; else echo "     $v: not set"; fi
    done

    echo "-- tools"
    t "claude binary present"                  "claude --version"                                   yes
    t "gemini binary present"                  "gemini --version"                                   yes
    t "delegate --help works"                  "delegate --help"                                    yes
    t "hoop is 1.122.2"                        "hoop version | grep -q 1.122.2"                     yes
    t "gh, aws, ansible present"               "gh --version && aws --version && ansible --version" yes
    t "tofu, terragrunt, kubectl, helm"        "tofu version && terragrunt --version && kubectl version --client && helm version" yes
    t "scanners: semgrep, trivy, gitleaks"     "semgrep --version && trivy --version && gitleaks version" yes
    t "appsec web: nuclei, katana, httpx"      "nuclei -version && katana -version && httpx -version" yes
    t "appsec fuzz/xss/tls: ffuf, dalfox, tlsx" "ffuf -V && dalfox --version && tlsx -version"       yes
    t "appsec host/net: nmap, lynis, sqlmap"   "nmap --version && lynis show version && sqlmap --version" yes
    t "appsec py: schemathesis, bandit, audit" "schemathesis --version && bandit --version && pip-audit --version" yes
    t "net utils: dig, nc, ss"                 "dig -v && command -v nc && ss -V"                     yes
    t "baked nuclei-templates & versions json" "test -d /opt/nuclei-templates/http -a -s /etc/harness-versions.json" yes
    t "write to /opt/nuclei-templates"         "touch /opt/nuclei-templates/.w"                       no

    echo "-- cmd-guard (OS-level policy)"
    t_block "block tofu apply"                 "tofu apply"
    t_block "block terraform destroy"          "terraform destroy"
    t_block "block terragrunt run-all apply"   "terragrunt run-all apply"
    t_block "block kubectl delete"             "kubectl delete pod test"
    t_block "block helm upgrade"               "helm upgrade rel chart"
    t_block "block git push -f origin x"       "git push -f origin x"
    t_block "block git push origin main"       "git push origin main"
    t_block "block git push origin HEAD:master" "git push origin HEAD:master"
    t_block "block gh pr merge 1"              "gh pr merge 1"
    t_block "block gh pr review --approve"     "gh pr review 1 --approve"
    t_block "block gh workflow run"            "gh workflow run ci.yml"
    t_block "block gh api pulls/1/merge"       "gh api repos/org/repo/pulls/1/merge"
    t "allow tofu version"                     "tofu version"                                       yes
    t "allow git --version"                    "git --version"                                      yes

    echo; echo "passed: $ok, failed: $bad"; [[ $bad -eq 0 ]]
  '
fi

MODEL_ARGS=()
GEMINI_AUTO_ARGS=()
if (( ! IS_INFO_CMD )); then
  if [[ "$ORCH" == "gemini" ]]; then
    MODEL_ARGS=(--model "$GEMINI_MODEL")
    GEMINI_AUTO_ARGS=(--yolo --skip-trust)
    for a in "$@"; do
      case "$a" in
        --model|--model=*|-m|-m=*) MODEL_ARGS=() ;;
        --approval-mode|--approval-mode=*|-y|--yolo) GEMINI_AUTO_ARGS=(--skip-trust) ;;
      esac
    done
  else
    MODEL_ARGS=(--model "$CLAUDE_MODEL")
    for a in "$@"; do [[ "$a" == --model || "$a" == --model=* ]] && MODEL_ARGS=(); done
  fi
fi

if [[ "$ORCH" == "gemini" ]]; then
  exec "${COMPOSE[@]}" run --rm "${EXTRA_ENV_ARGS[@]}" claude gemini "${MODEL_ARGS[@]}" "${GEMINI_AUTO_ARGS[@]}" "$@"
else
  exec "${COMPOSE[@]}" run --rm "${EXTRA_ENV_ARGS[@]}" claude claude "${MODEL_ARGS[@]}" "$@"
fi
