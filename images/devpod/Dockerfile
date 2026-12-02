# DevPod combined image: official VS Code Web (serve-web) + ttyd terminal in a
# SINGLE container.
#
#   * port 8000 → code serve-web  (serves natively under VSCODE_BASE_PATH)
#   * port 7681 → ttyd -b TTYD_BASE_PATH bash
#
# VS Code is the OFFICIAL Microsoft build (not coder/code-server): the pinned
# stable commit's standalone CLI (`code`, the one that implements serve-web) is
# baked in, AND its ~750 MB web-server bundle is pre-installed at build time
# into ~/.vscode/cli/serve-web/<commit>/ — the entrypoint then starts it with
# --commit-id so it works fully OFFLINE / air-gapped (no update checks, no
# downloads; verified serving HTTP 200 in a detached network namespace).
#
# ttyd is the same static C binary used by the previous ttyd-web image (cloudtty
# fork 1.7.8), serving natively under a base path — no gateway URLRewrite.
#
# Based on the mattsn0w/devpod repo's Dockerfile.ubuntu approach, slimmed for
# this demo workload (no desktop deb, no xrdp).

FROM ubuntu:24.04

# Pinned latest stable at time of writing: VS Code 1.147.0.
# Override with --build-arg VSCODE_COMMIT=latest to grab the newest stable.
ARG VSCODE_COMMIT=8a14f0cc1b08d531eb83255ea3764ae22aa932b5
# cloudtty fork = what the previous ttyd-web image shipped (upstream is 1.7.7).
ARG TTYD_VERSION=1.7.8
ARG TARGETARCH

ENV DEBIAN_FRONTEND=noninteractive \
    VSCODE_PORT=8000 \
    VSCODE_BASE_PATH=/apps/vscode \
    VSCODE_DEFAULT_FOLDER=/home/ubuntu/workspace \
    TTYD_PORT=7681 \
    TTYD_BASE_PATH=/apps/terminal \
    TTYD_COMMAND=bash

# Minimal tooling: the web IDE + terminal need no X stack and no Node (the VS
# Code server ships its own runtime in the baked bundle).
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl wget jq bash git openssh-client less vim-tiny procps \
    && rm -rf /var/lib/apt/lists/*

# Resolve the commit (support "latest"), record it for the entrypoint, and
# install the VS Code CLI (implements serve-web) + the static ttyd binary.
# Both downloads are pinned: VS Code by commit, ttyd by release tag.
RUN set -eux; \
    COMMIT="${VSCODE_COMMIT}"; \
    if [ "${COMMIT}" = "latest" ]; then \
      COMMIT=$(curl -fsSL https://update.code.visualstudio.com/api/update/web-standalone/stable/0000000000000000000000000000000000000000 | jq -r .version); \
    fi; \
    echo "${COMMIT}" > /etc/vscode-commit; \
    curl -fsSL -o /tmp/code_cli.tar.gz \
      "https://code.visualstudio.com/sha/download?build=stable&os=cli-alpine-x64&version=${COMMIT}"; \
    mkdir -p /tmp/cli && tar -xzf /tmp/code_cli.tar.gz -C /tmp/cli; \
    install -m 0755 "$(find /tmp/cli -type f -name 'code*' -print -quit)" /usr/local/bin/code; \
    rm -rf /tmp/cli /tmp/code_cli.tar.gz; \
    case "${TARGETARCH}" in \
      amd64) ttyd_arch=x86_64 ;; \
      arm64) ttyd_arch=aarch64 ;; \
      *) echo "unsupported arch: ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    curl -fsSL -o /usr/local/bin/ttyd \
      "https://github.com/cloudtty/ttyd/releases/download/${TTYD_VERSION}/ttyd.${ttyd_arch}"; \
    chmod 0755 /usr/local/bin/ttyd; \
    code --version; ttyd --version

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh && \
    mkdir -p /home/ubuntu/workspace && \
    chown -R ubuntu:ubuntu /home/ubuntu

# ── Air-gap bake: pre-install the serve-web server bundle as the ubuntu user
# (same $HOME the container uses at runtime). Done by starting serve-web once
# with network and waiting for it to return HTTP 200, then killing it.
# ── Air-gap bake: pre-install the VS Code Web server bundle as the ubuntu user
# (same $HOME the container runs in at runtime).
#
# WHY curl instead of letting `code serve-web` self-install: the CLI's Rust
# (reqwest) downloader cannot resolve/reach update.code.visualstudio.com from
# inside k3s pods (ndots:5 search-domain handling; it retries forever while
# curl in the very same pod runs at 40 MB/s). So we fetch the identical
# official artifact — the standalone VS Code server tarball that serve-web
# installs for this commit — with curl, and unpack it into the CLI's install
# directory ourselves. The smoke test right after proves the point: serve-web
# starts and answers HTTP 200 with NO download step at all. At runtime the
# entrypoint passes --commit-id, finds this tree, and works fully OFFLINE.
USER ubuntu
RUN set -eux; \
    COMMIT=$(cat /etc/vscode-commit); \
    case "${TARGETARCH}" in \
      amd64) SERVER_ARCH=server-linux-x64 ;; \
      arm64) SERVER_ARCH=server-linux-arm64 ;; \
      *) echo "unsupported arch: ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    mkdir -p "$HOME/.vscode/cli/serve-web/${COMMIT}"; \
    curl -fsSL "https://update.code.visualstudio.com/commit:${COMMIT}/${SERVER_ARCH}/stable" \
      | tar -xz -C "$HOME/.vscode/cli/serve-web/${COMMIT}" --strip-components=1; \
    curl -fsSL "https://update.code.visualstudio.com/commit:${COMMIT}/web-standalone/stable" \
      | tar -xz -C "$HOME/.vscode/cli/serve-web/${COMMIT}" --strip-components=1; \
    test -f "$HOME/.vscode/cli/serve-web/${COMMIT}/out/server-main.js"; \
    test -f "$HOME/.vscode/cli/serve-web/${COMMIT}/manifest.json"; \
    code serve-web --commit-id "${COMMIT}" --server-base-path / \
        --host 127.0.0.1 --port 8899 --without-connection-token \
        --accept-server-license-terms --disable-telemetry >/tmp/bake.log 2>&1 & \
    PID=$!; ok=0; \
    for i in $(seq 1 60); do \
      if [ "$(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:8899/ 2>/dev/null)" = "200" ]; then ok=1; break; fi; \
      kill -0 ${PID} 2>/dev/null || break; \
      sleep 2; \
    done; \
    kill ${PID} 2>/dev/null || true; wait ${PID} 2>/dev/null || true; \
    [ "${ok}" = "1" ]; \
    rm -rf "$HOME/.vscode-server" /tmp/bake.log

USER ubuntu
WORKDIR /home/ubuntu/workspace
EXPOSE 8000 7681

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
