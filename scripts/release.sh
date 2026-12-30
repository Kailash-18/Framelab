#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
rev=$(git rev-parse --short=12 HEAD)
previous=$(cat .last-release 2>/dev/null || true)
export RELEASE="$rev"
docker compose config --quiet
docker compose build api
healthy() {
  docker compose up -d --no-build --force-recreate --wait --wait-timeout 90 &&
  curl -fsS "http://${BIND_IP:-127.0.0.1}:${PORT:-8080}/health" &&
  curl -fsS "http://${BIND_IP:-127.0.0.1}:${PORT:-8080}/assets/config.json" |
    python3 -c 'import json,sys; assert json.load(sys.stdin)=={"base":"/api"}'
}
if healthy; then
  echo "$rev" > .last-release
else
  if [[ -n "$previous" && "$previous" != "$rev" ]]; then
    export RELEASE="$previous"
    healthy || { echo "Rollback failed, inspect logs"; exit 2; }
  fi
  exit 1
fi
