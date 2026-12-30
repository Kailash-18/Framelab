# Private AWS deployment

This is an optional infrastructure profile. Compose is the reproducible assignment deployment. No AWS resource is assumed free. Keep enable_deployment false unless every service is eligible under the assignment. ALB, NAT, public IPv4, EC2, EBS, storage and transfer can incur charges. Do not add a payment method.

## Topology and boundaries

Two public subnets serve the internet-facing ALB. Two private subnets reserve room for expansion. One private EC2 instance in the first zone runs the containers. Only the ALB security group reaches TCP 8080. TLS ends at the ALB. No plain HTTP listener is created. The host has no public address. The optional bastion permits SSH from one administrator /32 and can reach only the app's SSH port. Use ProxyJump with the private key on your workstation. Disable agent forwarding and password SSH on both trusted images.

An S3 gateway endpoint and instance role allow reading one versioned object. NAT defaults off. Enabling it adds a single zonal NAT gateway, EIP, default private route and HTTPS egress. It is unnecessary for the packaged release. No general inbound traffic is enabled by NAT.

The app stores state on an encrypted data volume in one zone. Replacing the host reattaches that disk. The data volume is destroyed by a full Terraform destroy. Back it up first. Two ALB zones do not make the app or database highly available.

## Preparation

1. Use a reviewed x86-64 Nitro Linux AMI with cloud-init, systemd, Docker Engine, Compose v2, Python 3, AWS CLI, curl, tar, NVMe by-id links, e2fsprogs and util-linux. Verify disk naming on the chosen AMI. Supply a separate patched bastion AMI if needed. Use a test account with short-lived AWS credentials.
2. Use a pre-existing private S3 bucket in the target region, public access blocked and SSE-S3 enabled. Run bash scripts/package.sh on a reviewed Linux checkout. Inspect and scan the packaged images, then upload artifacts/release.tar.gz under releases/<sha256>.tar.gz using the exact printed digest. The script does not upload anything. Protect write access to the bucket and review the digest independently.
3. Copy terraform.tfvars.example to terraform.tfvars. Set the AMIs, certificate ARN, source allowlist, bucket name, digest and region. Use an ACM certificate matching the intended proxied hostname. Keep credentials and private keys out of tfvars and Git. Use the bastion or an already approved private admin path to retrieve the host-generated credentials. Without one, interactive sign-in is unavailable.
4. From infra run terraform init -backend=false and terraform validate. For a real deployment configure protected encrypted state and locking before planning. Review the provider lock file and commit it. The guard intentionally blocks plans by default. Review the plan for replacements, public IPs, route tables and costs before any approved apply. There is no apply step in CI.
5. After provisioning, confirm the target is healthy, check cloud-init logs and verify the mounted filesystem before accepting traffic. Host secrets live in /srv/framelab/.env with mode 0600. Link DNS only after checking origin access. Review edge/README.md before enabling Cloudflare. The origin must trust only approved proxy sources.
6. To roll back, restore the previously reviewed digest and corresponding infrastructure revision. Replacement interrupts the single host. Allow the data volume to detach before reattachment. Verify the ledger and worker heartbeat. For teardown, back up state, retire DNS and review a destroy plan. Separately clean up externally managed artifacts and any retained snapshots.

## Review limits

The bootstrap formats only an empty dedicated disk identified by its Terraform volume ID. Inspect the device mapping and backup policy before use. The deployment assumes no custom KMS key, a same-region bucket and an existing certificate. Do not expose the demo directly to real customers. Before a multi-host rollout move the ledger to a managed database with separate roles, add an external monitor, rotate runtime secrets and verify recovery from backups.

