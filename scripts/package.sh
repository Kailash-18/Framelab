#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077

app=framelab:local
edge=nginxinc/nginx-unprivileged:stable-alpine
case "${1:-build}" in
  build)
    docker build --platform linux/amd64 -t "$app" .
    docker pull --platform linux/amd64 "$edge"
    ;;
  --from-tested)
    # The caller supplies the IDs captured before scanning and smoke testing.
    [[ $(docker image inspect -f '{{.Id}}' "$app") == "${APP_ID:?missing APP_ID}" ]]
    [[ $(docker image inspect -f '{{.Id}}' "$edge") == "${EDGE_ID:?missing EDGE_ID}" ]]
    ;;
  *) echo 'Expected build or --from-tested' >&2; exit 2 ;;
esac

mkdir -p artifacts
stage=$(mktemp -d)
trap 'rm -f "$stage/images.tar"; rmdir "$stage"' EXIT
docker save -o "$stage/images.tar" "$app" "$edge"
tar -czf artifacts/release.tar.gz compose.yaml compose.aws.yaml bootstrap.py edge/nginx.conf -C "$stage" images.tar
(
  cd artifacts
  sha256sum release.tar.gz > release.tar.gz.sha256
  printf 'S3 key: releases/%s.tar.gz\n' "$(cut -d' ' -f1 release.tar.gz.sha256)"
)
