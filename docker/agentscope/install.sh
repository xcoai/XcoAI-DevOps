#!/usr/bin/env bash
# AgentScope Service install/ops helper (official v2.1.0-BETA1 topology).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
COMPOSE=(docker compose -f docker-compose-agentscope.yml)
ENV_FILE="$ROOT/.env"
DEFAULT_VERSION="2.1.0-BETA1"
DEFAULT_REPOSITORY="ghcr.nju.edu.cn/agentscope-ai"

usage() {
  cat <<'EOF'
Usage:
  MIRROR=ghcr.nju.edu.cn ./agentscope/install.sh pull
  MIRROR=ghcr.nju.edu.cn ./agentscope/install.sh up
  ./agentscope/install.sh down|status|logs [service]
  ./agentscope/install.sh init|config

Commands:
  init      Generate/complete docker/.env, do not touch Docker
  pull      Pull the four AgentScope images and PostgreSQL
  up        Start the stack and wait for health checks
  down      Stop the stack (volumes are kept)
  status    Show container status
  logs      Show recent logs, optionally for one service
  config    Validate the compose configuration without printing secrets

Environment:
  MIRROR                        Image mirror host, e.g. ghcr.nju.edu.cn
  AGENTSCOPE_IMAGE_REPOSITORY   Full image namespace; overrides MIRROR
  AGENTSCOPE_SERVICE_VERSION    Release version, default 2.1.0-BETA1

Run from anywhere; the script changes to the docker/ directory itself.
EOF
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

need() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

compose() {
  "${COMPOSE[@]}" "$@"
}

get_env() {
  [[ -f "$ENV_FILE" ]] || return 0
  awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }' "$ENV_FILE"
}

put_env() {
  local key="$1" value="$2" tmp value_file
  tmp="$(mktemp "${ENV_FILE}.XXXXXX")"
  value_file="$(mktemp "${ENV_FILE}.value.XXXXXX")"
  # 值写入 600 权限临时文件，由 awk 读取，避免密钥出现在进程命令行/environ
  printf '%s\n' "$value" > "$value_file"
  if ! awk -F= -v k="$key" -v vf="$value_file" '
    BEGIN { getline v < vf; close(vf) }
    $1 == k { print k "=" v; found = 1; next }
    { print }
    END { if (!found) print k "=" v }
  ' "$ENV_FILE" > "$tmp"; then
    rm -f "$tmp" "$value_file"
    return 1
  fi
  rm -f "$value_file"
  mv "$tmp" "$ENV_FILE"
  chmod 600 "$ENV_FILE"
}

ensure_value() {
  local key="$1" value="$2"
  [[ -n "$(get_env "$key")" ]] || put_env "$key" "$value"
}

ensure_secret() {
  local key="$1" bytes="$2" current
  current="$(get_env "$key")"
  if [[ -z "$current" || "$current" == "123456" ]]; then
    put_env "$key" "$(openssl rand -hex "$bytes")"
  fi
}

init_env() {
  need openssl
  umask 077
  [[ -e "$ENV_FILE" ]] || : > "$ENV_FILE"
  chmod 600 "$ENV_FILE"

  if [[ -n "${MIRROR:-}" ]]; then
    [[ "$MIRROR" != *://* ]] || die "MIRROR must be a registry host/path without URL scheme"
    if [[ "$MIRROR" == */* ]]; then
      export AGENTSCOPE_IMAGE_REPOSITORY="${MIRROR%/}"
    else
      export AGENTSCOPE_IMAGE_REPOSITORY="${MIRROR%/}/agentscope-ai"
    fi
  fi
  if [[ -n "${AGENTSCOPE_IMAGE_REPOSITORY:-}" ]]; then
    put_env AGENTSCOPE_IMAGE_REPOSITORY "$AGENTSCOPE_IMAGE_REPOSITORY"
  else
    ensure_value AGENTSCOPE_IMAGE_REPOSITORY "$DEFAULT_REPOSITORY"
  fi

  if [[ -n "${AGENTSCOPE_SERVICE_VERSION:-}" ]]; then
    put_env AGENTSCOPE_SERVICE_VERSION "$AGENTSCOPE_SERVICE_VERSION"
  else
    ensure_value AGENTSCOPE_SERVICE_VERSION "$DEFAULT_VERSION"
  fi

  ensure_value AGENTSCOPE_POSTGRES_DB "agentscope"
  ensure_value AGENTSCOPE_POSTGRES_IMAGE "postgres:17"
  ensure_value AGENTSCOPE_BOOTSTRAP_ADMIN "admin"
  ensure_value AGENTSCOPE_BIND_ADDRESS "0.0.0.0"
  ensure_value AGENTSCOPE_GATEWAY_PORT "9970"
  ensure_value AGENTSCOPE_PUBLIC_URL "http://127.0.0.1:9970"
  ensure_value AGENTSCOPE_ALLOW_LOCAL_ENVIRONMENT "false"
  ensure_value AGENTSCOPE_MEM_LIMIT "768m"
  ensure_value AGENTSCOPE_DB_MEM_LIMIT "512m"

  ensure_secret AGENTSCOPE_POSTGRES_PASSWORD 24
  ensure_secret AGENTSCOPE_JWT_SECRET 32
  ensure_secret AGENTSCOPE_INTERNAL_TOKEN 32
  ensure_secret AGENTSCOPE_VAULT_MASTER_KEY 32
  ensure_secret AGENTSCOPE_BOOTSTRAP_PASSWORD 16

  local pg jwt internal vault bootstrap
  pg="$(get_env AGENTSCOPE_POSTGRES_PASSWORD)"
  jwt="$(get_env AGENTSCOPE_JWT_SECRET)"
  internal="$(get_env AGENTSCOPE_INTERNAL_TOKEN)"
  vault="$(get_env AGENTSCOPE_VAULT_MASTER_KEY)"
  bootstrap="$(get_env AGENTSCOPE_BOOTSTRAP_PASSWORD)"

  [[ "$pg" =~ ^[A-Za-z0-9._~-]+$ ]] || die "AGENTSCOPE_POSTGRES_PASSWORD must be URL-safe (letters, digits, . _ ~ -)"
  [[ ${#jwt} -ge 32 ]] || die "AGENTSCOPE_JWT_SECRET must be at least 32 characters"
  [[ ${#internal} -ge 32 ]] || die "AGENTSCOPE_INTERNAL_TOKEN must be at least 32 characters"
  [[ ${#vault} -ge 32 ]] || die "AGENTSCOPE_VAULT_MASTER_KEY must be at least 32 characters"
  [[ ${#bootstrap} -ge 12 && ${#bootstrap} -le 72 ]] || die "AGENTSCOPE_BOOTSTRAP_PASSWORD must be 12-72 bytes"
}

require_docker() {
  need docker
  docker compose version >/dev/null 2>&1 || die "Docker Compose v2 is required"
}

cmd="${1:-}"
if [[ $# -gt 0 ]]; then
  shift
fi

case "$cmd" in
  init)
    init_env
    echo "docker/.env is ready (mode 600)."
    echo "Admin user: $(get_env AGENTSCOPE_BOOTSTRAP_ADMIN); password: read AGENTSCOPE_BOOTSTRAP_PASSWORD from docker/.env."
    ;;
  pull)
    require_docker
    init_env
    echo "Image repository: $(get_env AGENTSCOPE_IMAGE_REPOSITORY)"
    echo "Service version: $(get_env AGENTSCOPE_SERVICE_VERSION)"
    compose pull
    ;;
  up)
    require_docker
    init_env
    compose up -d --wait --wait-timeout 600
    echo "Public URL: $(get_env AGENTSCOPE_PUBLIC_URL) (host port $(get_env AGENTSCOPE_GATEWAY_PORT))"
    echo "Admin user: $(get_env AGENTSCOPE_BOOTSTRAP_ADMIN); password: read AGENTSCOPE_BOOTSTRAP_PASSWORD from docker/.env."
    ;;
  down)
    require_docker
    init_env
    compose down
    ;;
  status)
    require_docker
    init_env
    compose ps
    ;;
  logs)
    require_docker
    init_env
    compose logs --tail=100 "$@"
    ;;
  config)
    require_docker
    init_env
    # --quiet 只校验语法，避免把 .env 中的密钥打印到终端/日志
    compose config --quiet
    echo "docker-compose-agentscope.yml is valid."
    ;;
  *)
    usage
    exit 2
    ;;
esac