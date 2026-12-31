"""Preview both saved destroy plans, then remove infrastructure before images."""
import json
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]


def terraform(stack, *args, read=False):
    result = subprocess.run(
        ["terraform", *args], cwd=ROOT / stack, check=True,
        stdout=subprocess.PIPE if read else None,
    )
    if read:
        return json.loads(result.stdout)


def main():
    target = None
    plans = {}
    with TemporaryDirectory(prefix="framelab-") as folder:
        for stack in ("infra", "registry"):
            outputs = terraform(stack, "output", "-json", read=True)
            scope = outputs.get("cleanup_scope", {}).get("value", {})
            plan = str(Path(folder) / (stack + ".tfplan"))
            terraform(stack, "plan", "-destroy", "-input=false", "-out=" + plan)
            data = terraform(stack, "show", "-json", plan, read=True)
            deletes = []
            for resource in data.get("resource_changes", []):
                change = resource["change"]
                if change["actions"] == ["no-op"]:
                    continue
                if change["actions"] != ["delete"]:
                    raise SystemExit("Unexpected plan action. Review Terraform manually.")
                before = change["before"]
                if resource["type"] == "aws_db_instance" and (
                    before.get("deletion_protection") or not before.get("skip_final_snapshot")
                ):
                    raise SystemExit("The database is still protected.")
                if resource["type"] == "aws_ecr_repository" and not before.get("force_delete"):
                    raise SystemExit("The registry is still protected.")
                if resource["type"] == "aws_s3_bucket" and not before.get("force_destroy"):
                    raise SystemExit("The telemetry bucket is still protected.")
                deletes.append(resource["address"])
            if not deletes:
                print(stack, "has nothing to remove in this workspace.")
                continue
            if scope.get("stack") != stack or scope.get("disposable") is not True:
                raise SystemExit("Apply allow_teardown=true first in " + stack)
            location = (scope["account"], scope["region"])
            if target and location != target:
                raise SystemExit("The stacks use different accounts or regions.")
            target = location
            plans[stack] = plan
            print(stack, *deletes, sep="\n  ")

        if not plans:
            return
        account, region = target
        print("AWS account", account, "region", region)
        print("Permanent deletion includes listed S3 log and metric history, RDS data and ECR images. No final snapshot.")
        phrase = "DELETE " + account
        if input("Type " + phrase + " to continue: ").strip() != phrase:
            raise SystemExit("Cancelled before deletion.")
        for stack, plan in plans.items():
            terraform(stack, "apply", "-input=false", plan)
        print("Saved plans applied. Check external resources separately.")


if __name__ == "__main__":
    main()
