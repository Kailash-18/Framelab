#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
: "${AWS_DEFAULT_REGION:?Set AWS_DEFAULT_REGION}"
: "${ECR_REGISTRY:?Set the private registry hostname}"
account=$(aws sts get-caller-identity --query Account --output text)
[[ "$ECR_REGISTRY" == "$account.dkr.ecr.$AWS_DEFAULT_REGION.amazonaws.com" ]] || exit 2
DOCKER_CONFIG=$(mktemp -d)
export DOCKER_CONFIG
trap 'docker logout "$ECR_REGISTRY" >/dev/null 2>&1 || true; rm -rf -- "${DOCKER_CONFIG:?}"' EXIT
aws ecr get-login-password | docker login --username AWS --password-stdin "$ECR_REGISTRY"
mkdir -p artifacts

publish() {
  local name=$1 source=$2 target="$ECR_REGISTRY/framelab/$1:$tag" digest
  docker tag "$source" "$target"
  docker push "$target"
  digest=$(aws ecr describe-images --repository-name "framelab/$name" \
    --image-ids "imageTag=$tag" --query 'imageDetails[0].imageDigest' --output text)
  [[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]
  if [[ "$name" =~ ^(prometheus|grafana|node-exporter|alertmanager|fluent-bit|loki|thanos)$ ]]; then
    printf '  "%s" = "%s"\n' "$name" "$digest" >> artifacts/monitoring.tfvars.tmp
  else
    printf '%s_digest = "%s"\n' "$name" "$digest" | tee -a artifacts/images.tfvars
  fi
}

case "${1:-}" in
  monitoring)
    tag=${2:?Choose a unique monitoring tag}
    echo 'monitoring_digests = {' > artifacts/monitoring.tfvars.tmp
    for name in prometheus grafana node-exporter alertmanager fluent-bit loki thanos; do
      case "$name" in
        fluent-bit) image=fluent/fluent-bit:4.0.9 ;;
        loki) image=grafana/loki:3.5.7 ;;
        thanos) image=quay.io/thanos/thanos:v0.39.2 ;;
        *) image=$(docker compose -f monitoring/compose.yaml config --no-consistency --format json | jq -er --arg name "$name" '.services[$name].image') ;;
      esac
      docker pull --platform linux/amd64 "$image"
      publish "$name" "$image"
    done
    echo '}' >> artifacts/monitoring.tfvars.tmp
    mv artifacts/monitoring.tfvars.tmp artifacts/monitoring.tfvars
    ;;
  seed)
    tag=${2:?Choose a unique seed tag}
    : > artifacts/images.tfvars
    docker build --platform linux/amd64 -f deploy/Dockerfile.edge -t framelab-edge:seed .
    docker build -f deploy/Dockerfile --platform linux/amd64 -t framelab:seed .
    publish edge framelab-edge:seed
    publish app framelab:seed
    if [[ "${3:-}" == --jenkins ]]; then
      docker build --platform linux/amd64 -f deploy/Dockerfile.postgres -t framelab-postgres:seed .
      publish postgres framelab-postgres:seed
      docker pull --platform linux/amd64 jenkins/jenkins:lts-jdk21
      publish controller jenkins/jenkins:lts-jdk21
      docker build --platform linux/amd64 -f infra/jenkins-agent.Dockerfile -t framelab:agent .
      publish agent framelab:agent
      docker pull --platform linux/amd64 python:3.14-alpine
      publish python python:3.14-alpine
      docker pull --platform linux/amd64 hashicorp/terraform:1.14.8
      publish terraform hashicorp/terraform:1.14.8
    fi
    ;;
  prepare)
    docker pull "$TF_IMAGE"
    docker pull "$EDGE_IMAGE"
    docker pull "$POSTGRES_IMAGE"
    docker build -f deploy/Dockerfile --build-arg PYTHON_IMAGE="$PYTHON_IMAGE" -t framelab:local .
    docker image inspect --format '{{.Id}}' framelab:local > artifacts/app.id
    ;;
  publish)
    [[ "$(git rev-parse HEAD)" == "$(git rev-parse refs/remotes/origin/main)" ]]
    tag="$(git rev-parse HEAD)-${BUILD_NUMBER:?}"
    : > artifacts/images.tfvars
    publish app "$(cat artifacts/app.id)"
    ;;
  *) echo 'Expected seed, monitoring, prepare or publish' >&2; exit 2 ;;
esac
