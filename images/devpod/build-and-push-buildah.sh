#!/usr/bin/env bash
# Build + push the combined devpod image (VS Code serve-web + ttyd, one
# container) using a BUILDHAH Job inside the cluster. Same approach as
# ../build-and-deploy-buildah.sh: the local docker daemon is unavailable, so
# the image is built by a privileged buildah pod (STORAGE_DRIVER=vfs) and
# pushed to the local registry.
#
# Usage:   ./build-and-push-buildah.sh
# Env:     IMAGE (default registry.co.slakin.net/local/devpod:latest)
#          VSCODE_COMMIT (default: pinned; "latest" = newest stable at build)
#          SKIP_CLEANUP=1 to keep the Job/ConfigMap for debugging
#
# NOTE the build downloads ~1 GB (VS Code CLI + web-server bundle + ttyd) and
# bakes the bundle into the image (~1.1 GB final). Expect a several-minute
# first build on the cluster's registry/disk bandwidth.
set -euo pipefail
cd "$(dirname "$0")"

IMAGE="${IMAGE:-registry.co.slakin.net/local/devpod:latest}"
BUILDHA_IMAGE="${BUILDHA_IMAGE:-quay.io/buildah/stable}"
VSCODE_COMMIT="${VSCODE_COMMIT:-8a14f0cc1b08d531eb83255ea3764ae22aa932b5}"
NS="${NS:-apps}"
JOB_NAME="devpod-buildah"
CM_NAME="devpod-src"
SKIP_CLEANUP="${SKIP_CLEANUP:-0}"
K="kubectl"

log()  { printf '\033[1;34m%s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m%s\033[0m\n' "$*"; }
err()  { printf '\033[1;31m%s\033[0m' "$*" >&2; }

log "=== 0. Preflight ==="
if ! $K get ns >/dev/null 2>&1; then err "ERROR: cluster unreachable via kubectl."; exit 1; fi
ok "cluster reachable (context: $($K config current-context 2>/dev/null || echo default))"

log "=== 1. Stage build context (Dockerfile + entrypoint.sh) into ConfigMap ${CM_NAME} ==="
$K create configmap "$CM_NAME" -n "$NS" \
  --from-file=Dockerfile=Dockerfile \
  --from-file=entrypoint.sh=entrypoint.sh \
  --dry-run=client -o yaml | $K apply -n "$NS" -f -
ok "ConfigMap staged"

log "=== 2. Create the buildah build Job ==="
cat > /tmp/"${JOB_NAME}".yaml <<YAML
apiVersion: batch/v1
kind: Job
metadata: { name: ${JOB_NAME}, namespace: ${NS}, labels: { app: ${JOB_NAME} } }
spec:
  backoffLimit: 1
  ttlSecondsAfterFinished: 600
  template:
    metadata: { labels: { app: ${JOB_NAME} } }
    spec:
      restartPolicy: Never
      containers:
      - name: build
        image: ${BUILDHA_IMAGE}
        imagePullPolicy: IfNotPresent
        securityContext:
          privileged: true
        command:
        - /bin/sh
        - -c
        - |
          set -eu
          export STORAGE_DRIVER=vfs
          buildah --version
          echo "=== [1/3] Reconstruct build context ==="
          CTX=/build-context
          mkdir -p \$CTX
          cp /src-cm/Dockerfile /src-cm/entrypoint.sh \$CTX/
          ls -la \$CTX
          echo "=== [2/3] buildah bud (bakes ~1GB VS Code web-server bundle) ==="
          buildah bud \\
            --network host \\
            --build-arg VSCODE_COMMIT=${VSCODE_COMMIT} \\
            --file \$CTX/Dockerfile \\
            -t ${IMAGE} \\
            \$CTX
          echo "=== [3/3] push ==="
          buildah push --tls-verify=false ${IMAGE} docker://${IMAGE}
          echo "=== BUILD_OK: pushed ${IMAGE} ==="
        volumeMounts:
        - name: src
          mountPath: /src-cm
          readOnly: true
      volumes:
      - name: src
        configMap: { name: ${CM_NAME} }
YAML

$K delete job "$JOB_NAME" -n "$NS" --wait=false >/dev/null 2>&1 || true
sleep 1
$K apply -n "$NS" -f /tmp/"${JOB_NAME}".yaml
ok "Job $JOB_NAME submitted"

log "=== 3. Follow build logs (first build can take several minutes) ==="
POD=""
for _ in $(seq 1 60); do
  POD=$($K get pods -n "$NS" -l "app=$JOB_NAME" -o name 2>/dev/null | head -1 | sed 's|pod/||' || true)
  [ -n "$POD" ] && break
  sleep 2
done
[ -z "$POD" ] && { err "ERROR: build Job pod never appeared."; exit 1; }
for _ in $(seq 1 90); do
  CS=$($K get pod "$POD" -n "$NS" -o jsonpath='{.status.containerStatuses[0].state}' 2>/dev/null || true)
  PH=$($K get pod "$POD" -n "$NS" -o jsonpath='{.status.phase}' 2>/dev/null || true)
  echo "$CS" | grep -q "running" && break
  [ "$PH" = "Succeeded" ] || [ "$PH" = "Failed" ] && break
  sleep 2
done
ok "following logs of pod: $POD"
timeout 1500 $K logs -f "$POD" -n "$NS" 2>&1 | tee /tmp/"${JOB_NAME}".log || true

log "=== 4. Verify build completion ==="
if $K wait --for=condition=complete "job/$JOB_NAME" -n "$NS" --timeout=30s >/dev/null 2>&1; then
  ok "build Job completed — ${IMAGE}"
else
  err "ERROR: build Job did NOT complete. Pod status:"
  $K get pod "$POD" -n "$NS" -o wide || true
  $K logs "$POD" -n "$NS" --tail=40 || true
  exit 1
fi

if [ "$SKIP_CLEANUP" != "1" ]; then
  log "=== 5. Cleanup ==="
  $K delete job "$JOB_NAME" -n "$NS" --wait=false >/dev/null 2>&1 || true
  $K delete configmap "$CM_NAME" -n "$NS" >/dev/null 2>&1 || true
  ok "cleaned up Job + ConfigMap"
fi
ok "DONE. Deploy with: kubectl apply -f ../../manifests/04-demo-workloads.yaml"
