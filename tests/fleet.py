"""Read-only checks through an existing Grafana tunnel and the operator AWS CLI."""
import getpass
import json
import subprocess

import httpx


def check_bucket(bucket, prefix, suffix):
    args = ["aws", "s3api", "list-objects-v2", "--bucket", bucket,
            "--prefix", prefix, "--output", "json", "--no-paginate"]
    while True:
        result = json.loads(subprocess.check_output(args))
        if any(item["Size"] and item["Key"].endswith(suffix)
               for item in result.get("Contents", [])):
            return
        if not result.get("NextContinuationToken"):
            raise SystemExit(f"No archived data found in {bucket}. Check the upload interval and logs.")
        args = args[:args.index("--no-paginate") + 1]
        args.extend(["--continuation-token", result["NextContinuationToken"]])


def check_grafana(client):
    client.get("/api/dashboards/uid/framelab-fleet").raise_for_status()
    for uid, endpoint, query in [
        ("fleet", "api/v1/query", 'up{job="framelab"} == 1'),
        ("logs", "loki/api/v1/query_range", '{project="framelab"}'),
    ]:
        response = client.get(f"/api/datasources/proxy/uid/{uid}/{endpoint}",
                              params={"query": query})
        response.raise_for_status()
        series = response.json()["data"]["result"]
        if not series:
            raise SystemExit(f"Empty result for {uid}. Check targets, traffic and discovery.")
        print(uid, "returned", len(series), "series or streams")


def main():
    buckets = json.loads(subprocess.check_output(
        ["terraform", "-chdir=infra", "output", "-json", "telemetry_buckets"]))
    if not {"logs", "metrics"} <= buckets.keys():
        raise SystemExit("Enable the seven-image S3 configuration first.")
    password = getpass.getpass("Grafana admin password: ")
    with httpx.Client(base_url="http://127.0.0.1:3000", timeout=20,
                      auth=("admin", password), trust_env=False) as client:
        check_grafana(client)
    check_bucket(buckets["metrics"], "", "/meta.json")
    check_bucket(buckets["logs"], "fake/", "")
    print("S3 contains a Thanos block descriptor and Loki tenant data.")


if __name__ == "__main__":
    main()
