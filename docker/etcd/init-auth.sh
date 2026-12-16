#!/usr/bin/env bash
# Enable etcd root authentication for the RAG profile.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT/.env"
CONTAINER="${ETCD_CONTAINER:-x-etcd}"
ETCDCTL="/usr/local/bin/etcdctl"

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

need() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

get_env() {
  [[ -f "$ENV_FILE" ]] || return 0
  awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }' "$ENV_FILE"
}

need docker
password="${ETCD_ROOT_PASSWORD:-$(get_env ETCD_ROOT_PASSWORD)}"
[[ -n "$password" ]] || die "ETCD_ROOT_PASSWORD is not set in docker/.env"
[[ "$password" != *[[:space:]]* ]] || die "ETCD_ROOT_PASSWORD must not contain whitespace"

running="$(docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null || true)"
[[ "$running" == "true" ]] || die "$CONTAINER is not running; start the data stack with --profile rag first"

status=""
for _ in {1..15}; do
  status="$(ETCDCTL_USER=root ETCDCTL_PASSWORD="$password" \
    docker exec -e ETCDCTL_USER -e ETCDCTL_PASSWORD "$CONTAINER" "$ETCDCTL" auth status 2>/dev/null || true)"
  if [[ "$status" == *"Authentication Status: true"* ]]; then
    echo "etcd authentication is already enabled."
    exit 0
  fi
  [[ "$status" == *"Authentication Status: false"* ]] && break
  sleep 2
done
[[ "$status" == *"Authentication Status: false"* ]] || die "$CONTAINER is not ready or auth status is unavailable"

# etcd 官方镜像是 distroless，无 shell；直接 docker exec etcdctl，密码经 stdin 传入。
printf '%s\n' "$password" | docker exec -i "$CONTAINER" "$ETCDCTL" user add root --interactive=false >/dev/null 2>&1 || true
docker exec "$CONTAINER" "$ETCDCTL" role add root >/dev/null 2>&1 || true
docker exec "$CONTAINER" "$ETCDCTL" user grant-role root root >/dev/null 2>&1 || true
docker exec "$CONTAINER" "$ETCDCTL" auth enable >/dev/null

echo "etcd authentication enabled. Restart x-milvus if it is already running."