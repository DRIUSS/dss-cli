#!/usr/bin/env bash
# Unified entrypoint: delegates to bin/dss-cli.
set -euo pipefail
REPO_DIR="$(dirname "$(realpath "$0")")"
exec "$REPO_DIR/bin/dss-cli" "$@"
