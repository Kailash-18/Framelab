"""Render EC2 startup scripts with synthetic inputs for Bash syntax checks."""
import base64
import json
import subprocess
import sys
from pathlib import Path


def render(path, **overrides):
    fields = (
        "registry region app edge compose override nginx db_host project "
        "storage_role logs_bucket metrics_bucket app_sg controller_ip image "
        "parameter postgres python terraform"
    )
    values = dict.fromkeys(fields.split(), "example")
    values.update(minimum_hosts=2, block_minutes=5, **overrides)
    inputs = json.dumps(json.dumps(values))
    expression = f'base64encode(templatefile("{path}", jsondecode({inputs})))'
    result = subprocess.run(
        ["terraform", "console", "-no-color"], input=expression + "\n",
        text=True, stdout=subprocess.PIPE, check=True,
    )
    return base64.b64decode(json.loads(result.stdout), validate=True)


def scripts():
    images = {}
    for profile in ("base", "monitoring", "archive"):
        if profile == "monitoring":
            images.update(dict.fromkeys(["node-exporter", "prometheus", "grafana", "alertmanager"], "test"))
        if profile == "archive":
            images.update(dict.fromkeys(["loki", "thanos", "fluent-bit"], "test"))
        yield profile, render("infra/boot.sh.tftpl", monitoring=images,
                              archive=profile == "archive", queue_scaling=bool(images))
    for role in ("agent", "controller"):
        yield role, render(f"infra/jenkins-{role}.sh.tftpl")


if __name__ == "__main__":
    directory = Path(sys.argv[1])
    for name, body in scripts():
        (directory / (name + ".sh")).write_bytes(body)
