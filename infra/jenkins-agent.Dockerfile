FROM docker:27.5.1-cli AS docker-cli
FROM jenkins/inbound-agent:jdk21

USER root
COPY --from=docker-cli /usr/local/bin/docker /usr/local/bin/docker
COPY --from=docker-cli /usr/local/libexec/docker/cli-plugins/ /usr/local/libexec/docker/cli-plugins/
RUN apt-get update \
    && apt-get install -y --no-install-recommends python3 python3-pip python3-venv git ca-certificates awscli \
    && rm -rf /var/lib/apt/lists/*
USER jenkins
