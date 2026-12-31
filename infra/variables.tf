variable "enable_deployment" {
  description = "Explicit opt-in only after a cost and assignment eligibility review."
  type        = bool
  default     = false
}

variable "region" {
  type    = string
  default = "ap-south-1"
  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+(-[a-z]+)?-[0-9]+$", var.region))
    error_message = "Use a valid AWS region name."
  }
}

variable "name" {
  type    = string
  default = "framelab"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,20}$", var.name))
    error_message = "Use a short lower-case AWS resource prefix."
  }
}

variable "vpc_cidr" {
  type    = string
  default = "10.42.0.0/16"
  validation {
    condition     = can(regex("^(10[.][0-9]{1,3}|172[.](1[6-9]|2[0-9]|3[01])|192[.]168)[.]0[.]0/16$", var.vpc_cidr)) && can(cidrnetmask(var.vpc_cidr))
    error_message = "Choose an unused private IPv4 /16."
  }
}

variable "app_ami" {
  description = "Trusted Linux AMI with Docker, Compose v2, AWS CLI, SSM Agent, curl, Python 3 and cloud-init."
  type        = string
  default     = ""
}

variable "metrics_block_minutes" {
  description = "Prometheus block duration before Thanos upload. Use 5 for short verification runs."
  type        = number
  default     = 30
  validation {
    condition     = contains([5, 30, 120], var.metrics_block_minutes)
    error_message = "Choose 5, 30 or 120 minutes."
  }
}

variable "monitoring_digests" {
  description = "Optional ECR image digests for the host monitoring stack."
  type        = map(string)
  default     = {}
  validation {
    condition = length(var.monitoring_digests) == 0 || (
      (keys(var.monitoring_digests) == tolist(["alertmanager", "grafana", "node-exporter", "prometheus"]) ||
      keys(var.monitoring_digests) == tolist(["alertmanager", "fluent-bit", "grafana", "loki", "node-exporter", "prometheus", "thanos"])) &&
      alltrue([for digest in values(var.monitoring_digests) : can(regex("^sha256:[a-f0-9]{64}$", digest))])
    )
    error_message = "Use the four local monitoring digests, all seven S3 monitoring digests, or an empty map."
  }
}

variable "instance_type" {
  type    = string
  default = "t3.small"
}

variable "enable_nat" {
  type    = bool
  default = false
}

variable "enable_bastion" {
  type    = bool
  default = false
}

variable "enable_jenkins" {
  description = "Create a private Jenkins controller and one private inbound build agent. Requires NAT for SSM and build downloads."
  type        = bool
  default     = false
}

variable "jenkins_controller_type" {
  description = "EC2 size for the Jenkins controller. A small instance is suitable only for a short lab."
  type        = string
  default     = "t3.small"
}

variable "jenkins_agent_type" {
  description = "EC2 size for the Jenkins build agent."
  type        = string
  default     = "t3.small"
}

variable "jenkins_agent_parameter_name" {
  description = "Existing SSM SecureString name holding the Jenkins inbound-agent secret. Never put the secret in Terraform."
  type        = string
  default     = "/framelab/jenkins/agent-secret"
}

variable "bastion_ami" {
  type    = string
  default = ""
}

variable "admin_cidr" {
  description = "Operator public IPv4 /32 for the optional bastion."
  type        = string
  default     = ""
}

variable "ssh_key_name" {
  description = "Existing EC2 public key pair name, never private key material."
  type        = string
  default     = ""
}

variable "allowed_https" {
  description = "Trusted client /32s or reviewed Cloudflare origin ranges."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for ip in var.allowed_https : try(cidrhost(ip, 0) == split("/", ip)[0] && can(cidrnetmask(ip)) && tonumber(split("/", ip)[1]) >= 8, false)])
    error_message = "Allow only explicit IPv4 ranges."
  }
}

variable "certificate_arn" {
  description = "Existing ACM certificate in the ALB region."
  type        = string
  default     = ""
}

variable "enable_ha" {
  description = "Paid profile with two minimum hosts, independent NAT routes and Multi-AZ RDS."
  type        = bool
  default     = false
}

variable "max_hosts" {
  type    = number
  default = 3
  validation {
    condition     = contains([2, 3], var.max_hosts)
    error_message = "Choose 2 or 3 hosts."
  }
}

locals {
  minimum_hosts = var.enable_ha ? 2 : 1
}

variable "account_id" {
  description = "Expected AWS account. The provider rejects a different account."
  type        = string
  default     = ""
}

variable "zones" {
  description = "Two distinct availability zones in the chosen region."
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b"]
  validation {
    condition     = length(var.zones) == 2 && length(distinct(var.zones)) == 2
    error_message = "Choose exactly two different availability zones."
  }
}

variable "hostname" {
  description = "Exact DNS name accepted by the TLS listener."
  type        = string
  default     = ""
  validation {
    condition = var.hostname == "" || (length(var.hostname) <= 128 && length(split(".", var.hostname)) >= 2 && alltrue([
      for label in split(".", var.hostname) : can(regex("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$", label))
    ]))
    error_message = "Use a lowercase DNS name without a wildcard, scheme or port."
  }
}

variable "app_digest" {
  type    = string
  default = ""
}

variable "postgres_digest" {
  type    = string
  default = ""
}

variable "edge_digest" {
  type    = string
  default = ""
}

variable "controller_digest" {
  type    = string
  default = ""
}

variable "agent_digest" {
  type    = string
  default = ""
}

variable "python_digest" {
  type    = string
  default = ""
}

variable "terraform_digest" {
  type    = string
  default = ""
}

variable "trusted_proxy_cidrs" {
  description = "Only reviewed reverse proxy ranges from allowed_https. Never add ordinary clients."
  type        = set(string)
  default     = []
}

variable "agent_kms_key_arn" {
  type        = string
  description = "Optional customer managed key for the Jenkins enrollment SecureString."
  default     = ""
  validation {
    condition     = var.agent_kms_key_arn == "" || can(regex("^arn:aws:kms:[a-z0-9-]+:[0-9]{12}:key/[a-f0-9-]+$", var.agent_kms_key_arn))
    error_message = "Provide a KMS key ARN or leave empty for aws/ssm."
  }
}

variable "jenkins_agent_ami" {
  description = "Dedicated systemd host with Docker Engine, rootless extras, uidmap and subordinate ID allocation."
  type        = string
  default     = ""
}

variable "queue_scaling" {
  description = "Publish a billable CloudWatch metric for queue-based scaling."
  type        = bool
  default     = false
}
