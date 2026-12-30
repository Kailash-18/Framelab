# Private AWS deployment

This is an optional infrastructure profile. Compose is the reproducible assignment deployment. No AWS resource is assumed free. Keep enable_deployment false unless every service is eligible under the assignment. ALB, NAT, public IPv4, EC2, EBS, storage and transfer can incur charges. Do not add a payment method.

## Topology and boundaries

Two public subnets serve the internet-facing ALB. Two private subnets reserve room for expansion. One private EC2 instance in the first zone runs the containers. Only the ALB security group reaches TCP 8080. TLS ends at the ALB. No plain HTTP listener is created. The host has no public address. The optional bastion permits SSH from one administrator /32 and can reach only the app's SSH port. Use ProxyJump with the private key on your workstation. Disable agent forwarding and password SSH on both trusted images.

An S3 gateway endpoint and instance role allow reading one versioned object. NAT defaults off. Enabling it adds a single zonal NAT gateway, EIP, default private route and HTTPS egress. It is unnecessary for the packaged release. No general inbound traffic is enabled by NAT.

The app stores state on an encrypted data volume in one zone. Replacing the host reattaches that disk. The data volume blocks a full destroy while its prevent_destroy rule is present. A backup and an explicit decision about retention are required before teardown. Leaving resources running can cost money. Two ALB zones do not make the app or database highly available.

## Preparation

1. Use a reviewed x86-64 Nitro Linux AMI with cloud-init, systemd, Docker Engine, Compose v2, Python 3, AWS CLI, curl, tar, NVMe by-id links, e2fsprogs and util-linux. Verify disk naming on the chosen AMI. Supply a separate patched bastion AMI if needed. Use a test account with short-lived AWS credentials.
2. Use a pre-existing private S3 bucket in the target region, public access blocked and SSE-S3 enabled. Use the candidate artifact from the successful main workflow and verify release.tar.gz.sha256. For an independent local build, run bash scripts/package.sh on a reviewed Linux checkout. Inspect and scan the packaged images, then upload artifacts/release.tar.gz under releases/<sha256>.tar.gz using the exact printed digest. The script does not upload anything. Protect write access to the bucket and review the digest independently.
3. Copy terraform.tfvars.example to terraform.tfvars. Set the account ID, two available zones, exact hostname, AMIs, certificate ARN, source allowlist, bucket name, digest and region. Changing the first zone moves the persistent disk and is blocked by its lifecycle guard. Use an ACM certificate matching the intended proxied hostname. Keep credentials and private keys out of tfvars and Git. Use the bastion or an already approved private admin path to retrieve the host-generated credentials. Without one, interactive sign-in is unavailable.
4. From infra run terraform init -backend=false and terraform validate. For a real deployment configure protected encrypted state and locking before planning. Review the provider lock file and commit it. The guard intentionally blocks plans by default. Review the plan for replacements, public IPs, route tables and costs before any approved apply. There is no apply step in CI.
5. After provisioning, confirm the target is healthy, check cloud-init logs and verify the mounted filesystem before accepting traffic. Host secrets live in /srv/framelab/.env with mode 0600. Link DNS only after checking origin access. Review edge/README.md before enabling Cloudflare. The origin must trust only approved proxy sources.
6. To roll back, restore the previously reviewed digest and corresponding infrastructure revision. Replacement interrupts the single host. Allow the data volume to detach before reattachment. Verify the ledger and worker heartbeat. For teardown, back up state, retire DNS and review a destroy plan. Separately clean up externally managed artifacts and any retained snapshots.

## Review limits

The bootstrap formats only an empty dedicated disk identified by its Terraform volume ID. Inspect the device mapping and backup policy before use. The deployment assumes no custom KMS key, a same-region bucket and an existing certificate. Do not expose the demo directly to real customers. Before a multi-host rollout move the ledger to a managed database with separate roles, add an external monitor, rotate runtime secrets and verify recovery from backups.
## Validation without a deployment

Use Terraform 1.10 or later in a clean directory without real backend configuration. CI uses 1.14.8. Provider installation requires registry access.

    terraform -chdir=infra init -backend=false
    terraform -chdir=infra validate
    terraform -chdir=infra test

The five test cases use mock AWS and plan only. They check private defaults, optional SSH and egress, rejection of a public listener CIDR, overbroad admin access and a disabled deployment. They cannot establish real IAM permissions, certificate validity, AMI contents or cost eligibility.

For real state, use a separate checkout. Copy backend.s3.tf.example to backend.tf and backend.hcl.example to backend.hcl. Set a unique key in a private versioned bucket, restrict object and lock-file permissions and initialize with terraform init -backend-config=backend.hcl. Never commit the real backend configuration, state, plan files or AWS credentials. Keep state separate from the release bucket.

The listener rejects unknown hostnames with 404. A hostname rule is not authentication. Restrict the listener security group to reviewed sources. The instance policy permits reading only the selected artifact through its own VPC endpoint. The endpoint also checks the calling role and TLS. The release bucket and its policy remain external prerequisites.
