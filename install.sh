#!/usr/bin/env bash
# Idempotent installer for dss-cli.
# Installs ~/.local/bin/dss-cli without modifying ~/.vault, ~/break-glass or existing tools.
set -euo pipefail

REPO_DIR="$(dirname "$(realpath "$0")")"
BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"

echo "=== Installing dss-cli from $REPO_DIR ==="

command -v bash >/dev/null 2>&1 || { echo "ERROR: bash is required" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "ERROR: python3 is required" >&2; exit 1; }

if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
  echo "  [OK]   Docker & docker compose detected"
else
  echo "  [WARN] Docker / docker compose not detected (needed for recommended --docker mode; --native mode still works)"
fi

mkdir -p "$BIN_DIR"
ln -sfn "$REPO_DIR/bin/dss-cli" "$BIN_DIR/dss-cli"
echo "  [OK]   Symlink: $BIN_DIR/dss-cli -> $REPO_DIR/bin/dss-cli"

case ":$PATH:" in
  *":$BIN_DIR:"*)
    echo "  [OK]   $BIN_DIR is already in PATH"
    ;;
  *)
    echo
    echo "  [NOTE] Add $BIN_DIR to your PATH (e.g. ~/.bashrc or ~/.zshrc):"
    echo "         export PATH=\"$BIN_DIR:\$PATH\""
    ;;
esac

echo
echo "Next steps:"
echo "  1. dss-cli init      # configure workspace, registry image (optional) and API keys"
echo "  2. dss-cli doctor    # verify sandbox isolation, proxy, tools and cmd-guard"
echo "  3. dss-cli           # launch session (works in Kitty, tmux, VS Code terminal)"
