#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
state_file="${RELEASE_STATE_FILE:-.last-release}"
state_tmp=$(mktemp "${state_file}.tmp.XXXXXX")

trap 'rm -f "$state_tmp"' EXIT

rev=$(git rev-parse --short=12 HEAD)
export RELEASE="$rev"
docker compose config --quiet
services=(api edge)
if docker compose config --services | grep -qx postgres; then
  services+=(postgres)
fi
rollback_tag="${rev}-$$"
captured=0
for service in "${services[@]}"; do
  container=$(docker compose ps -q "$service")
  if [[ -n "$container" ]]; then
    image_id=$(docker inspect --format '{{.Image}}' "$container")
    docker tag "$image_id" "framelab-rollback-$service:$rollback_tag"
    captured=$((captured+1))
  fi
done
if (( captured > 0 && captured != ${#services[@]} )); then
  echo "Incomplete existing stack; refusing release"
  exit 1
fi
docker compose build "${services[@]}"
healthy() {
  docker compose up -d --no-build --force-recreate --wait --wait-timeout 90 &&
  curl -fsS "http://${BIND_IP:-127.0.0.1}:${PORT:-8080}/health" &&
  curl -fsS "http://${BIND_IP:-127.0.0.1}:${PORT:-8080}/assets/config.json" |
    python3 -c 'import json,sys; assert json.load(sys.stdin)=={"base":"/api"}'
}
if healthy; then
  printf '%s\n' "$rev" > "$state_tmp"
  mv -f -- "$state_tmp" "$state_file"
else
  if (( captured == ${#services[@]} )); then
    export APP_IMAGE="framelab-rollback-api:$rollback_tag"
    export EDGE_IMAGE="framelab-rollback-edge:$rollback_tag"
    if [[ " ${services[*]} " == *" postgres "* ]]; then
      export POSTGRES_IMAGE="framelab-rollback-postgres:$rollback_tag"
    fi
    healthy || { echo "Rollback failed, inspect logs"; exit 2; }
  else
    echo "No complete previous stack to roll back"
  fi
  exit 1
fi
