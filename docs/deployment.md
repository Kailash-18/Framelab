# Deployment setup

The Terraform examples select the two-zone HA recording profile. They keep creation disabled and leave account-specific values blank. AWS credentials, an approved domain and certificate, the selected subnets, AMIs, and ECR digests must be supplied before apply.

## Local prerequisites

- AWS CLI v2 with an authenticated deployment identity and permission for the listed AWS services.
- Docker Desktop running Linux containers, Bash, Terraform 1.14.8, and Python 3.14.
- An AWS account ID, two available zones in the selected region, your current public IPv4 /32, a domain, and a matching ACM certificate in the same region.
- A reviewed Linux AMI with Docker Engine, Compose v2, AWS CLI, SSM Agent, PostgreSQL 16 client, the current RDS CA bundle at `/etc/framelab/rds-ca.pem`, cloud-init, and NVMe disk tools.

## Deployment sequence

1. Copy `registry/terraform.tfvars.example` to `registry/terraform.tfvars`. Fill the account ID and region. Keep `allow_teardown = true` for a recording stack.
2. In `registry`, run `terraform init`, review `terraform plan`, and apply it. This creates the private ECR repositories.
3. Authenticate Docker for Linux containers and set `AWS_DEFAULT_REGION` and `ECR_REGISTRY`. From the project root, seed the app and edge images with `bash scripts/ecr.sh seed recording-01`. This creates `artifacts/images.tfvars` with immutable image digests. Docker must be running.
4. Copy the digest values into `infra/terraform.tfvars.example` copied as `infra/terraform.tfvars`. Set the real account ID, region, two zones, hostname, certificate ARN, `allowed_https` to your public IPv4 /32, and `app_ami`. Set `enable_deployment = true`. Keep `enable_ha = true`, `enable_nat = true`, and `allow_teardown = true` for the planned recording profile.
5. Create three SSM SecureString parameters in the same region. `/framelab/db/api` and `/framelab/db/worker` hold distinct database role passwords. `/framelab/app/env` holds JSON keys `SIGNING_KEY`, `LUNA_PASSWORD`, `RIVER_PASSWORD`, and `OPS_PASSWORD`, each a distinct 64-character lowercase hex string. Keep values out of Terraform, shell history, screenshots, and Git.
6. In `infra`, run `terraform init`, inspect the complete plan, and apply it. Terraform provisions the ALB, a two-zone Auto Scaling Group with two minimum and three maximum instances, Multi-AZ RDS, and two NAT gateways. Application startup waits for the schema and role passwords.
7. Run the PostgreSQL schema once on the new empty RDS database using the admin setup in `db/README.md`. Start with the `framelab_admin` password from Secrets Manager and use `\password` to set the API and worker role passwords to the matching SSM values. The instances finish startup after both roles work.
8. Check that the ALB has two healthy targets in different zones. Sign in as Kailash, submit a job, and confirm the Operations page sees the workers. Record only after those checks succeed.

## Teardown

Save your recording outside this repository. From the project root run `python scripts/teardown.py`, inspect both plans, then type the requested account confirmation. The script removes the infrastructure and then the ECR repositories. The recording profile discards the RDS database without a final snapshot. Check the AWS billing console afterward for resources created outside Terraform.

## Current blockers

The local Docker Linux engine is unavailable, the AWS CLI session has expired, and account, domain, certificate, AMI, and network allowlist values are not supplied. The app/edge images and RDS migration have not been executed. The Terraform examples are staged for the two-zone profile, but apply must wait until these prerequisites are addressed and the final plan is reviewed.
