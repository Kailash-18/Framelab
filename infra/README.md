# Private AWS deployment

This is an optional infrastructure profile. Compose is the reproducible assignment deployment. No AWS resource is assumed free. Keep enable_deployment false unless every service is eligible under the assignment. ALB, NAT, public IPv4, EC2, EBS, storage and transfer can incur charges. Do not add a payment method.

## Topology and boundaries

The ALB spans two public subnets and forwards HTTPS traffic to private EC2 targets on port 8080. Each host runs Nginx, the API and one worker. Use the app_group output to find current instance IDs. The optional bastion accepts SSH from one administrator /32.

| Profile | Minimum | Maximum | Database | Egress |
|---|---:|---:|---|---|
| Lower-cost example | 1 | 2 | Single-AZ RDS | One shared NAT |
| enable_ha = true | 2 | 3 | Multi-AZ RDS | One NAT per zone |

Set max_hosts to 2 or 3. CPU target tracking aims for 60%. A minimum of one permits downtime during replacement. With HA enabled the group balances across two private subnets. Check actual placement and target health before claiming failover. Rolling refresh can temporarily add capacity. The steady-state maximum is not a spending cap.

Optional queue_scaling publishes a CloudWatch sample every minute from each host. The policy targets eight outstanding jobs per active worker, matching the default slot count. Short bursts may clear before the policy reacts. This adds billable metrics and API calls. Monitor the framelab-jobs.timer on each host. The ALB checks API and database readiness. Check worker heartbeats separately.

Keep deployment disabled for zero AWS spend. These profiles target fresh infrastructure. Before migrating any older deployment preserve existing disks, credentials and database backups and inspect the replacement plan. Each new host loads shared credentials from SSM and stores no durable job state. Rate counters and request history remain per process. Jenkins is outside the application group.

Internet traffic from private subnets leaves through the configured NAT gateways. Set enable_nat to true for AWS deployment. The application role can pull only the app and edge repositories. The agent can push only app. ECR login requires a registry token, while repository permissions control actual image access.

## First release

1. Provision the independent [registry](../registry/main.tf) Terraform root with the same account_id and region as infra. Review its plan separately. It creates private immutable repositories with scanning on push. Keep both Terraform states separate. Registry storage and scanning may incur costs.
2. On a trusted Linux amd64 workstation with Docker and short-lived AWS credentials, export AWS_DEFAULT_REGION and ECR_REGISTRY (the hostname before the first slash in a repository URL). From the project root run `bash scripts/ecr.sh seed release-01 --jenkins`. Omit --jenkins for app only. This one-time import uses upstream base images and writes the ECR digests to artifacts/images.tfvars. Use a fresh tag for another import. Review scan findings and the image sources before deployment.
3. Copy the generated digest lines into infra/terraform.tfvars in place of the empty values. The app and worker share one image. Nginx uses edge. The postgres image is for Jenkins smoke builds only. EC2 receives Compose, bootstrap and Nginx configuration through user data and pulls images from private ECR by digest. No deployment credentials go in user data.
4. For subsequent releases use the trusted main Pipeline job with a full origin/main checkout. Select PUBLISH_ECR to push the smoke-tested application image. Review its scan and use the archived app_digest with the matching source revision in a reviewed Terraform plan. Restore the prior digests and revision for rollback. Retain deployed images. GitHub Actions performs independent checks and has no registry write access.

## Optional Jenkins controller and agent

Set `enable_jenkins = true` only for a short, reviewed recording. This adds a private Jenkins controller and one private inbound agent in the first zone, independent of the app group. Both have encrypted root disks and no public IP. The web UI binds to loopback. Only the agent security group can reach TCP 50000. Use Systems Manager port forwarding to open the controller on your own computer; there is no public Jenkins URL.

This profile requires `enable_nat = true`. The agent needs outbound HTTPS for GitHub and dependency downloads, and the controller uses Systems Manager through that route. An explicit deny blocks Parameter Store reads by the controller. NAT gateway, EIP, and two EC2 instances add charges while they exist. `t3.small` is a low-cost lab starting point and can be slow or run out of memory. These resources are not represented as free tier eligible.

Install the PostgreSQL 16 client and trusted RDS CA bundle on the application AMI. Use the application AMI prerequisites below and install amazon-ssm-agent on the controller image. For jenkins_agent_ami use a dedicated Linux image with Python 3, AWS CLI, cloud-init and Docker Engine. The system daemon runs the agent. Install docker-ce-rootless-extras, uidmap, dbus-user-session and subordinate UID/GID allocation in the AMI. Cloud-init creates flbuild, enables lingering, installs the user service and resolves its socket dynamically. Use cgroup v2 with delegated controllers for resource limits. Keep that user out of the system docker group. The build container sees only the rootless socket. It still has host networking, workspace access and the EC2 role. Use a dedicated trusted main job. A compromised job can act as the build user.

The controller's Jenkins home is on its encrypted root disk. It survives a reboot but not instance replacement or termination. Export configuration and back it up before changing the controller. Jenkins is a single controller and one static agent; this is a learning deployment, not a highly available service.

### Jenkins setup after approved provisioning

1. Start a Systems Manager port-forwarding session to the output `jenkins_controller_instance_id`, remote port 8080, and local port 8080. The workstation needs AWS CLI, Session Manager plugin, and an authorized AWS identity. Open `http://127.0.0.1:8080`. Read the initial unlock password from the controller container logs through an SSM shell session. Set the built-in node to zero executors after setup with the suggested plugins and enable Jenkins security.
2. In **Manage Jenkins > Nodes**, create a permanent inbound node named `framelab-agent`, with label `framelab-agent`, remote root `/var/lib/jenkins-agent`, and one executor. Enable fixed inbound TCP port 50000. From a trusted controller SSM shell, read the X-Instance-Identity header from the local Jenkins login response. Store a JSON object with keys `secret` (the node's 64 hex characters) and `identity` (the controller's base64 public identity) as one SSM SecureString named by jenkins_agent_parameter_name. Replace old bare secret values. Use the default aws/ssm key or supply agent_kms_key_arn and authorize the agent in the key policy. Keep credentials out of logs, Git and Terraform. The agent uses direct JNLP4 with that identity. Re-enroll after a controller replacement.
3. Point a trusted main-only Pipeline job at the repository's `Jenkinsfile`. The file runs Python tests and security checks, Terraform formatting/validation/mock tests, then the Docker Compose smoke check. The agent host must have the required tools listed above. Restrict job configuration and builds to trusted maintainers. The agent role can upload app images even if the publish option is off. Restrict the job to reviewed code. Jenkins user permissions require configuration during installation.
4. For cleanup, back up Jenkins home, remove the Jenkins node and SecureString, review the Terraform destroy plan, and then terminate the instances and NAT gateway.

Use an AMI with root mapping /dev/xvda and a root snapshot no larger than 24 GiB. Hosts use encrypted disposable root disks.

## Preparation

1. Use a reviewed x86-64 Nitro Linux AMI with cloud-init, systemd, Docker Engine, Compose v2, Python 3, AWS CLI, curl, tar, NVMe by-id links, e2fsprogs and util-linux. Verify disk naming on the chosen AMI. Supply a separate patched bastion AMI if needed. Use a test account with short-lived AWS credentials.
2. Complete the first release steps above.
3. Copy terraform.tfvars.example to terraform.tfvars. Set the account ID, two available zones, exact hostname, AMIs, certificate ARN, source allowlist, image digests and region. Use an ACM certificate matching the hostname. Arrange an admin path for the first migration before launching.
4. From infra run terraform init -backend=false and terraform validate. For a real deployment configure protected encrypted state and locking before planning. Review the provider lock file and commit it. The guard intentionally blocks plans by default. Review the plan for replacements, public IPs, route tables and costs before any approved apply. There is no apply step in CI.
5. Complete db/README.md during bootstrap. Verify the ALB target count, distinct zones in HA mode, database TLS, and worker heartbeats before linking DNS.
6. Restore the last reviewed image digests and configuration. Monitor the rolling refresh and reconcile unfinished jobs. Back up RDS before teardown.

## Review limits

Before production use, test restore and failover, aggregate alerts externally and enforce shared rate limits.
## Validation without a deployment

Use Terraform 1.10 or later in a clean directory without real backend configuration. CI uses 1.14.8. Provider installation requires registry access.

    terraform -chdir=infra init -backend=false
    terraform -chdir=infra validate
    terraform -chdir=infra test

The six test cases use mock AWS and plan only. They check private app placement with NAT, optional SSH, rejection of a public listener CIDR, overbroad admin access, a disabled deployment, and the HA profile. They cannot establish real IAM permissions, certificate validity, AMI contents or cost eligibility.

For real state, use a separate checkout. Copy backend.s3.tf.example to backend.tf and backend.hcl.example to backend.hcl. Set a unique key in a private versioned bucket, restrict object and lock-file permissions and initialize with terraform init -backend-config=backend.hcl. Never commit the real backend configuration, state, plan files or AWS credentials.

The listener rejects unknown hostnames with 404. A hostname rule is not authentication. Restrict the listener security group to reviewed sources.


## Client addresses

The ALB must append the connecting address to X-Forwarded-For. Terraform trusts the two ALB subnet ranges in Nginx. When Cloudflare is active, add only its reviewed proxy ranges to trusted_proxy_cidrs and restrict allowed_https to those ranges. Direct clients must never be trusted proxies. Nginx handles per-address limits and overwrites the forwarded header. Direct Python runs retain application address limits. A local Docker gateway can still mask the original address.

## Database

Follow [database preparation](../db/README.md) before applying. The PostgreSQL 16 instance defaults to single-AZ with encrypted storage, seven days of backups and deletion protection. Its subnet group spans both private subnets. Only the app security group can initiate connections on TCP 5432. The application role can read the two SSM database passwords and the shared app parameter. RDS, backups and Secrets Manager can incur costs. For protected deployments review retention and choose a unique final snapshot identifier before disabling protection.

## One-command teardown

Use dedicated Terraform workspaces and dedicated ECR repositories. Before provisioning, set `allow_teardown = true` in both `infra/terraform.tfvars` and `registry/terraform.tfvars`. Use the same AWS account and region. Apply both configurations during setup. For existing stacks review and apply the change first. This turns off database deletion protection, skips the final snapshot and permits deletion of repositories containing images. Leave this flag false for data you need to keep.

Save the recording, evidence and any required backups outside these stacks. From the project root, with the same initialized backends, workspaces, credentials and variable files used for deployment, run:

```sh
python scripts/teardown.py
```

Check both plans, the account, region and resource names. Enter the displayed confirmation once. Infrastructure goes first, then the registry. A failure stops the sequence. Resolve the error and rerun to plan the remaining resources. An empty workspace does not prove another workspace is empty.

Only resources tracked by these two states are covered. Check separately for existing snapshots, manually created SSM parameters, keys, DNS records, certificates, AMIs, log groups and the Terraform state bucket. Keep shared resources and state intact. Verify billing after cleanup.

## Ready-to-deploy checklist

See [deployment steps](../docs/deployment.md) for account settings. The example keeps HA, queue scaling, Jenkins and the bastion off. It permits permanent teardown. Infrastructure deployment is disabled by default. The separate registry stack can create ECR repositories once a valid account is configured.

Both profiles route same-region S3 traffic from private subnets through an S3 gateway endpoint. The endpoint has no additional fee and avoids NAT processing for eligible object transfers, including monitoring archives. AWS still charges for the NAT gateway, load balancer, public IPv4 addresses and storage.
