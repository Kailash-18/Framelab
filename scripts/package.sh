#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
mkdir -p artifacts
stage=$(mktemp -d)
trap 'rm -f "$stage/images.tar"; rmdir "$stage"' EXIT
docker build --platform linux/amd64 -t framelab:local .
docker pull --platform linux/amd64 nginxinc/nginx-unprivileged:stable-alpine
docker save -o "$stage/images.tar" framelab:local nginxinc/nginx-unprivileged:stable-alpine
tar -czf artifacts/release.tar.gz compose.yaml compose.aws.yaml bootstrap.py edge/nginx.conf -C "$stage" images.tar
digest=$(sha256sum artifacts/release.tar.gz | cut -d' ' -f1)
printf 'Reviewed artifact key releases/%s.tar.gz\n' "$digest"

