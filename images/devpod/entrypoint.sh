#!/usr/bin/env bash
# Runs VS Code serve-web and ttyd side-by-side in ONE container.
# If either process dies, the entrypoint exits (non-zero) so Kubernetes
# restarts the pod and BOTH services come back consistent.
set -u

: "${VSCODE_PORT:=8000}" "${VSCODE_BASE_PATH:=/apps/vscode}"
: "${TTYD_PORT:=7681}" "${TTYD_BASE_PATH:=/apps/terminal}" "${TTYD_COMMAND:=bash}"
: "${VSCODE_DEFAULT_FOLDER:=/home/ubuntu/workspace}"

COMMIT="${VSCODE_COMMIT:-$(cat /etc/vscode-commit 2>/dev/null || true)}"
commit_args=()
[ -n "${COMMIT}" ] && commit_args=(--commit-id "${COMMIT}")

log() { printf '[devpod] %s\n' "$*"; }

# --- ttyd web terminal -------------------------------------------------------
# -W writable, -b base-path => page at $TTYD_BASE_PATH/, WS at .../ws, token at .../token
ttyd -W -p "${TTYD_PORT}" -b "${TTYD_BASE_PATH}" ${TTYD_COMMAND} &
ttyd_pid=$!

# --- VS Code Web (official Microsoft serve-web, offline via baked commit) ----
code serve-web "${commit_args[@]}" \
  --host 0.0.0.0 --port "${VSCODE_PORT}" \
  --server-base-path "${VSCODE_BASE_PATH}" \
  --default-folder "${VSCODE_DEFAULT_FOLDER}" \
  --without-connection-token \
  --accept-server-license-terms \
  --disable-telemetry &
code_pid=$!

log "ttyd        pid=${ttyd_pid}  :${TTYD_PORT}${TTYD_BASE_PATH}"
log "serve-web   pid=${code_pid}  :${VSCODE_PORT}${VSCODE_BASE_PATH}  commit=${COMMIT:-<installed>}"

trap 'kill "${ttyd_pid}" "${code_pid}" 2>/dev/null' TERM INT

# wait -n: return as soon as EITHER child exits -> container exits -> k8s restarts.
wait -n "${ttyd_pid}" "${code_pid}"
rc=$?
log "a child exited (rc=${rc}); stopping the other and shutting down"
kill "${ttyd_pid}" "${code_pid}" 2>/dev/null
wait 2>/dev/null
exit "${rc}"
