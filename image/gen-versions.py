#!/usr/bin/env python3
"""Generate /etc/harness-versions.json during Docker image build."""

import datetime
import json
import os
import re
import subprocess
import sys

SEMVER_RE = re.compile(r"\b(\d+\.\d+\.\d+)\b")


def cmd_ver(argv: list[str]) -> str:
    try:
        out = subprocess.check_output(argv, stderr=subprocess.STDOUT, text=True, timeout=10).strip()
        m = SEMVER_RE.search(out)
        if m:
            return m.group(1)
        return out.splitlines()[-1].strip() if out else ""
    except Exception:
        return ""


def main() -> int:
    manifest = {
        "built_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "packages": {
            "@google/gemini-cli": {"version": cmd_ver(["gemini", "--version"]), "source": "npm"},
            "gh": {"version": sys.argv[2], "repo": "cli/cli", "source": "github"},
            "nuclei": {"version": sys.argv[3], "repo": "projectdiscovery/nuclei", "source": "github"},
            "nuclei-templates": {
                "version": sys.argv[4],
                "repo": "projectdiscovery/nuclei-templates",
                "source": "github",
            },
            "katana": {"version": sys.argv[5], "repo": "projectdiscovery/katana", "source": "github"},
            "httpx": {"version": sys.argv[6], "repo": "projectdiscovery/httpx", "source": "github"},
            "tlsx": {"version": sys.argv[7], "repo": "projectdiscovery/tlsx", "source": "github"},
            "ffuf": {"version": sys.argv[8], "repo": "ffuf/ffuf", "source": "github"},
            "dalfox": {"version": sys.argv[9], "repo": "hahwul/dalfox", "source": "github"},
            "hoop": {"version": sys.argv[1], "pinned": True, "source": "pinned"},
            "trivy": {"version": cmd_ver(["trivy", "--version"]), "source": "base"},
            "semgrep": {"version": cmd_ver(["semgrep", "--version"]), "source": "base"},
            "gitleaks": {"version": cmd_ver(["gitleaks", "version"]), "source": "base"},
        },
    }
    with open("/etc/harness-versions.json", "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2)
        fh.write("\n")
    os.chmod("/etc/harness-versions.json", 0o644)
    return 0


if __name__ == "__main__":
    sys.exit(main())
