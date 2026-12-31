# Deploy FrameLab to AWS

The assignment requires free tiers only. Use [local Compose](../README.md#run-locally) for the submission. These steps describe an optional, billable AWS environment. The registry apply can create resources even when the application stack is disabled.

Run the commands from the repository root in a Linux shell with AWS CLI, Terraform, Python and Docker. Confirm the account with `aws sts get-caller-identity`. Check `docker info` before starting. Use separate Terraform state for each directory.

## 1. Prepare the images

Copy `registry/terraform.tfvars.example` to `registry/terraform.tfvars`. Set the account and region. The examples enable permanent cleanup, including deletion of images and RDS data without a final snapshot. Set `allow_teardown = false` in both stacks for retained data.

```bash
export AWS_DEFAULT_REGION=ap-south-1
export ECR_REGISTRY="$(aws sts get-caller-identity --query Account --output text).dkr.ecr.${AWS_DEFAULT_REGION}.amazonaws.com"
terraform -chdir=registry init
terraform -chdir=registry plan -out=registry.tfplan
terraform -chdir=registry apply registry.tfplan
bash scripts/ecr.sh seed release-01
```

Review each plan before applying. Use a new tag for each release. Append `--jenkins` only when provisioning the private controller and agent. Review the scan findings before promoting the digests.

## 2. Configure the application

For private Grafana with S3 logs and metrics, follow the [monitoring setup](../monitoring/README.md#aws) before the infrastructure plan. The seven monitoring images run on the existing ASG. Review the host size, S3 retention and teardown settings.

Copy `infra/terraform.tfvars.example` to `infra/terraform.tfvars`. Fill the account, zones, prepared AMI, hostname, regional ACM certificate ARN and HTTPS source ranges. Replace the empty digests with values from `artifacts/images.tfvars`. Follow the [AMI and Jenkins requirements](../infra/README.md). Jenkins needs its own agent AMI and `enable_jenkins = true`.

Arrange access for the first database migration. For the included bastion set `enable_bastion = true`, `bastion_ami`, `ssh_key_name` and your public IPv4 address as `admin_cidr` with a /32 mask. Create all three [SSM SecureString parameters](../db/README.md) before launch. Each value in the application JSON must be a distinct 64-character lowercase hexadecimal string.

## 3. Launch and verify

For an approved paid environment, set `enable_deployment = true` after reviewing costs. The example starts with one private application host, scales to two on CPU, and uses one NAT gateway and Single-AZ RDS. A zone failure can interrupt service. For independent egress and database failover, set `enable_ha = true` and `max_hosts = 3`. Enable `queue_scaling` separately if queue delay justifies a custom metric.

```bash
terraform -chdir=infra init
terraform -chdir=infra validate
terraform -chdir=infra plan -out=app.tfplan
terraform -chdir=infra apply app.tfplan
terraform -chdir=infra output
```

Apply [the schema and role passwords](../db/README.md) once while the hosts wait. Check for one healthy load balancer target in the lower-cost configuration. With HA enabled, check for at least two healthy targets in different zones. Point the hostname at the load balancer and follow the [Cloudflare rollout](../edge/README.md) if needed. Submit one job over HTTPS and verify completion, one charge and a healthy worker.

## 4. Clean up

Save recordings and required backups first. For dedicated stacks provisioned with teardown enabled, run `python scripts/teardown.py` and review both plans. Check the [cleanup scope](../infra/README.md#one-command-teardown) for resources outside Terraform.
