# Agent image: base image (claude, tofu, terragrunt, kubectl, helm, trivy, semgrep, gitleaks, checkov, node/npm)
# plus Gemini CLI, AppSec/PoC toolset, delegate bridge, OS-level cmd-guard and harness tools.
ARG BASE_IMAGE=dss-cli-base:latest
FROM ${BASE_IMAGE}
USER root

# Pin hoop CLI to match your gateway version if you use hoop.dev.
ARG HOOP_VERSION=1.122.2
ARG GH_VERSION=2.106.1
ARG GEMINI_CLI_VERSION=latest
ARG NUCLEI_VERSION=3.11.1
ARG NUCLEI_TEMPLATES_VERSION=10.5.4
ARG KATANA_VERSION=1.9.0
ARG HTTPX_VERSION=1.13.0
ARG TLSX_VERSION=1.5.0
ARG FFUF_VERSION=2.3.0
ARG DALFOX_VERSION=3.3.0

RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      ca-certificates curl unzip python3-pip python3-venv openssh-client \
      nmap lynis sqlmap dnsutils netcat-openbsd iproute2; \
    rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    curl -fsSL "https://releases.hoop.dev/release/${HOOP_VERSION}/hoop_${HOOP_VERSION}_Linux_x86_64.tar.gz" -o /tmp/hoop.tgz; \
    mkdir /tmp/hoop; tar -xzf /tmp/hoop.tgz -C /tmp/hoop; install -m 0755 /tmp/hoop/hoop /tmp/hoop/hoop_rs /usr/local/bin/; rm -rf /tmp/hoop /tmp/hoop.tgz; \
    hoop version | grep -q "\"version\":\"${HOOP_VERSION}\""

RUN set -eux; \
    curl -fsSL "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_amd64.tar.gz" -o /tmp/gh.tgz; \
    tar -xzf /tmp/gh.tgz -C /tmp; install -m 0755 "/tmp/gh_${GH_VERSION}_linux_amd64/bin/gh" /usr/local/bin/gh; \
    rm -rf /tmp/gh.tgz "/tmp/gh_${GH_VERSION}_linux_amd64"; gh --version

RUN set -eux; \
    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/aws.zip; \
    unzip -q /tmp/aws.zip -d /tmp; /tmp/aws/install; rm -rf /tmp/aws /tmp/aws.zip; aws --version

RUN set -eux; \
    pip3 install --no-cache-dir --break-system-packages ansible-core pyjwt requests; \
    ansible --version | head -1

# Isolated venv for Python AppSec CLI tools so Python `httpx` does not collide with ProjectDiscovery `httpx`.
RUN set -eux; \
    python3 -m venv /opt/venv-appsec; \
    /opt/venv-appsec/bin/pip install --no-cache-dir schemathesis bandit pip-audit; \
    ln -sf /opt/venv-appsec/bin/schemathesis /usr/local/bin/schemathesis; \
    ln -sf /opt/venv-appsec/bin/bandit /usr/local/bin/bandit; \
    ln -sf /opt/venv-appsec/bin/pip-audit /usr/local/bin/pip-audit; \
    schemathesis --version && bandit --version && pip-audit --version

# ProjectDiscovery + Web AppSec binaries (pinned versions, overridable via `dss-cli update`).
RUN set -eux; \
    install_zip() { \
      local url="$1" bin="$2"; \
      curl -fsSL "$url" -o /tmp/pkg.zip; \
      mkdir -p /tmp/pkg; unzip -qo /tmp/pkg.zip -d /tmp/pkg; \
      install -m 0755 "/tmp/pkg/${bin}" "/usr/local/bin/${bin}"; \
      rm -rf /tmp/pkg /tmp/pkg.zip; \
    }; \
    install_zip "https://github.com/projectdiscovery/nuclei/releases/download/v${NUCLEI_VERSION}/nuclei_${NUCLEI_VERSION}_linux_amd64.zip" nuclei; \
    install_zip "https://github.com/projectdiscovery/katana/releases/download/v${KATANA_VERSION}/katana_${KATANA_VERSION}_linux_amd64.zip" katana; \
    install_zip "https://github.com/projectdiscovery/httpx/releases/download/v${HTTPX_VERSION}/httpx_${HTTPX_VERSION}_linux_amd64.zip" httpx; \
    install_zip "https://github.com/projectdiscovery/tlsx/releases/download/v${TLSX_VERSION}/tlsx_${TLSX_VERSION}_linux_amd64.zip" tlsx; \
    curl -fsSL "https://github.com/ffuf/ffuf/releases/download/v${FFUF_VERSION}/ffuf_${FFUF_VERSION}_linux_amd64.tar.gz" -o /tmp/ffuf.tgz; \
    mkdir -p /tmp/ffuf; tar -xzf /tmp/ffuf.tgz -C /tmp/ffuf; install -m 0755 /tmp/ffuf/ffuf /usr/local/bin/ffuf; rm -rf /tmp/ffuf /tmp/ffuf.tgz; \
    curl -fsSL "https://github.com/hahwul/dalfox/releases/download/v${DALFOX_VERSION}/dalfox-v${DALFOX_VERSION}-linux-x86_64-musl.tar.gz" -o /tmp/dalfox.tgz; \
    mkdir -p /tmp/dalfox; tar -xzf /tmp/dalfox.tgz -C /tmp/dalfox; \
    DALFOX_BIN="$(find /tmp/dalfox -type f -name dalfox | head -n1)"; \
    install -m 0755 "$DALFOX_BIN" /usr/local/bin/dalfox; rm -rf /tmp/dalfox /tmp/dalfox.tgz; \
    nuclei -version && katana -version && httpx -version && tlsx -version && ffuf -V && dalfox --version

# Preload nuclei-templates read-only into /opt/nuclei-templates so nuclei works offline in the sandbox.
RUN set -eux; \
    curl -fsSL "https://github.com/projectdiscovery/nuclei-templates/archive/refs/tags/v${NUCLEI_TEMPLATES_VERSION}.tar.gz" -o /tmp/nt.tgz; \
    mkdir -p /opt/nuclei-templates; \
    tar -xzf /tmp/nt.tgz --strip-components=1 -C /opt/nuclei-templates; \
    rm -f /tmp/nt.tgz; \
    chmod -R a+rX /opt/nuclei-templates

# Gemini CLI (default orchestrator + AppSec/security-reviewer worker).
RUN set -eux; \
    npm install -g "@google/gemini-cli@${GEMINI_CLI_VERSION}"; \
    npm cache clean --force; \
    gemini --version

# Record baked package versions for `dss-cli check-updates` / `update`.
COPY gen-versions.py /tmp/gen-versions.py
RUN set -eux; \
    python3 /tmp/gen-versions.py \
      "$HOOP_VERSION" "$GH_VERSION" "$NUCLEI_VERSION" "$NUCLEI_TEMPLATES_VERSION" \
      "$KATANA_VERSION" "$HTTPX_VERSION" "$TLSX_VERSION" "$FFUF_VERSION" "$DALFOX_VERSION"; \
    rm -f /tmp/gen-versions.py; \
    cat /etc/harness-versions.json

# Multi-model worker bridge, OS-level command guard, GitHub App token wrapper and gitconfig.
COPY delegate /usr/local/bin/delegate
COPY cmd-guard /usr/local/lib/harness/cmd-guard
COPY gh-wrapper /tmp/gh-wrapper
COPY gitconfig /etc/gitconfig
RUN set -eux; \
    chmod 0755 /usr/local/bin/delegate /usr/local/lib/harness/cmd-guard; \
    mkdir -p /usr/local/libexec /usr/local/lib/harness/real; \
    mv /usr/local/bin/gh /usr/local/libexec/gh; \
    install -m 0755 /tmp/gh-wrapper /usr/local/bin/gh; \
    rm /tmp/gh-wrapper; \
    chmod 0644 /etc/gitconfig; \
    for bin in tofu terraform terragrunt kubectl helm git; do \
        real_path="$(command -v "$bin")"; \
        mv "$real_path" "/usr/local/lib/harness/real/$bin"; \
        ln -s /usr/local/lib/harness/cmd-guard "$real_path"; \
    done

WORKDIR /workspace
CMD ["gemini"]
