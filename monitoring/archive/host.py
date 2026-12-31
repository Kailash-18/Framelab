"""Prepare telemetry on the EC2 host. Run from /opt/framelab as root."""
import ipaddress
import json
import os
import subprocess
import sys
import time
from pathlib import Path
from string import Template

SETTINGS = Path("generated")
SESSION = Path("/srv/framelab/session")
HERE = Path(__file__).resolve().parent


def aws(*args):
    result = subprocess.run(
        ["aws", *args, "--region", os.environ["AWS_REGION"], "--output", "json"],
        check=True, stdout=subprocess.PIPE, timeout=25,
    )
    return json.loads(result.stdout)


def write(path, value, private=False):
    tmp = path.with_suffix(".new")
    tmp.write_text(value)
    if private:
        tmp.chmod(0o400)
        os.chown(tmp, 10001, 10001)
    else:
        tmp.chmod(0o644)
    tmp.replace(path)


def rotate():
    path = SESSION / "current"
    if path.exists() and time.time() - path.stat().st_mtime < 1800:
        return
    token = aws("sts", "assume-role", "--role-arn", os.environ["STORAGE_ROLE"],
                "--role-session-name", os.environ["HOST_ID"],
                "--duration-seconds", "3600")["Credentials"]
    token["Token"] = token.pop("SessionToken")
    token["Expiration"] = token["Expiration"].replace("+00:00", "Z")
    write(path, json.dumps(token), private=True)


def discover():
    addresses = aws("ec2", "describe-instances", "--filters",
                    "Name=instance.group-id,Values=" + os.environ["APP_SG"],
                    "Name=instance-state-name,Values=running",
                    "--query", "Reservations[].Instances[].[InstanceId,PrivateIpAddress]")
    peers = sorted(str(ipaddress.IPv4Address(ip)) for name, ip in addresses
                   if name != os.environ["HOST_ID"] and ip)
    targets = [{"targets": [ip + ":10901" for ip in peers]}] if peers else []
    write(SETTINGS / "peers.json", json.dumps(targets))
    return peers


def configure(peers):
    host = os.environ["HOST_ID"]
    source = Path("monitoring/prometheus/prometheus.yml").read_text()
    labels = "  external_labels: {project: framelab, host_id: " + host + "}"
    write(SETTINGS / "prometheus.yml", source.replace("global:", "global:\n" + labels, 1))
    region = os.environ["AWS_REGION"]
    bucket = {"type": "S3", "config": {
        "bucket": os.environ["METRICS_BUCKET"], "region": region,
        "endpoint": "s3." + region + ".amazonaws.com", "aws_sdk_auth": True,
    }}
    write(SETTINGS / "bucket.yml", json.dumps(bucket))
    config = Template((HERE / "loki.yaml.tmpl").read_text())
    write(SETTINGS / "loki.yaml", config.substitute(
        os.environ, SEEDS=json.dumps([ip + ":7946" for ip in peers])))


def install():
    def metadata(*args):
        return subprocess.check_output(
            ["curl", "-fsS", "--max-time", "5", "--noproxy", "*", *args],
            text=True).strip()

    base = "http://169.254.169.254/latest/"
    token = metadata("-X", "PUT", "-H", "X-aws-ec2-metadata-token-ttl-seconds: 60",
                     base + "api/token")
    header = "X-aws-ec2-metadata-token: " + token
    with Path("deployment.env").open("a") as file:
        for name, field in [("HOST_ID", "instance-id"), ("HOST_IP", "local-ipv4")]:
            value = metadata("-H", header, base + "meta-data/" + field)
            print(name + "=" + value, file=file)
            os.environ[name] = value
    SETTINGS.mkdir(exist_ok=True)
    SETTINGS.chmod(0o755)
    SESSION.mkdir(mode=0o700, exist_ok=True)
    os.chown(SESSION, 0, 10001)
    SESSION.chmod(0o750)
    for attempt in range(12):
        try:
            rotate()
            configure(discover())
            break
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
            if attempt == 11:
                raise
            time.sleep(5)
    for suffix in ("service", "timer"):
        unit = "framelab-storage." + suffix
        Path("/etc/systemd/system", unit).write_text((HERE / unit).read_text())
    subprocess.run(["systemctl", "daemon-reload"], check=True)
    subprocess.run(["systemctl", "enable", "--now", "framelab-storage.timer"], check=True)


if __name__ == "__main__":
    os.umask(0o077)
    for line in Path("deployment.env").read_text().splitlines():
        key, _, value = line.partition("=")
        if key in {"AWS_REGION", "APP_SG", "STORAGE_ROLE", "LOGS_BUCKET",
                   "METRICS_BUCKET", "HOST_IP", "HOST_ID"}:
            os.environ[key] = value
    if sys.argv[1] == "install":
        install()
    else:
        rotate()
        discover()
