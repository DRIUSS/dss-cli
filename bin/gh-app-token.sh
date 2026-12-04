#!/usr/bin/env bash
# Mint a one-hour GitHub App installation token. Runs on the host, never inside the sandbox:
# the App private key stays in ~/.vault and the agent only ever gets the short-lived token.
#
#   gh-app-token.sh <app-id> <installation-id> <private-key.pem>   → prints the token
#   gh-app-token.sh --jwt <app-id> <private-key.pem>               → prints only the App JWT (for testing)
set -euo pipefail

b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
jwt() {  # <app-id> <key>
  local now header payload sig
  now=$(date +%s)
  header=$(printf '{"alg":"RS256","typ":"JWT"}' | b64)
  payload=$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' "$((now-60))" "$((now+540))" "$1" | b64)
  sig=$(printf '%s.%s' "$header" "$payload" | openssl dgst -sha256 -sign "$2" -binary | b64)
  printf '%s.%s.%s' "$header" "$payload" "$sig"
}

if [[ "${1:-}" == "--jwt" ]]; then jwt "$2" "$3"; echo; exit 0; fi
[[ $# -eq 3 && -r "$3" ]] || { echo "usage: $0 <app-id> <installation-id> <private-key.pem>" >&2; exit 2; }

curl -fsS -m 30 -X POST \
  -H "Authorization: Bearer $(jwt "$1" "$3")" \
  -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28" \
  "https://api.github.com/app/installations/$2/access_tokens" \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])'
