terraform {
  required_version = ">= 1.10, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region              = var.region
  allowed_account_ids = var.account_id == "" ? null : [var.account_id]
  default_tags {
    tags = { Project = var.name, Environment = "demo", ManagedBy = "terraform" }
  }
}

resource "terraform_data" "guard" {
  lifecycle {
    precondition {
      condition     = var.enable_deployment
      error_message = "Deployment disabled. Verify eligibility and costs before opting in."
    }
    precondition {
      condition = (
        can(regex("^[0-9]{12}$", var.account_id)) &&
        length(var.allowed_https) > 0 && var.hostname != "" &&
        startswith(var.certificate_arn, "arn:aws:acm:${var.region}:${var.account_id}:certificate/") &&
        alltrue([for zone in var.zones : startswith(zone, var.region) && length(zone) == length(var.region) + 1]) &&
        can(regex("^ami-([a-f0-9]{8}|[a-f0-9]{17})$", var.app_ami)) &&
        var.enable_nat && length(setsubtract(var.trusted_proxy_cidrs, var.allowed_https)) == 0 &&
        alltrue([for digest in [var.app_digest, var.edge_digest] : can(regex("^sha256:[a-f0-9]{64}$", digest))])
      )
      error_message = "Check account, zones, hostname, AMI, certificate, allowlist, NAT and ECR digests."
    }
    precondition {
      condition = !var.enable_bastion || (
        can(cidrnetmask(var.admin_cidr)) && endswith(var.admin_cidr, "/32") &&
        var.ssh_key_name != "" && can(regex("^ami-([a-f0-9]{8}|[a-f0-9]{17})$", var.bastion_ami))
      )
      error_message = "Bastion needs a trusted /32, a key pair and a dedicated AMI."
    }
    precondition {
      condition = !var.enable_jenkins || (
        can(regex("^ami-([a-f0-9]{8}|[a-f0-9]{17})$", var.jenkins_agent_ami)) &&
        var.enable_nat &&
        can(regex("^/[A-Za-z0-9_.\\-/]{1,240}$", var.jenkins_agent_parameter_name)) &&
        alltrue([for digest in [var.controller_digest, var.agent_digest, var.python_digest, var.terraform_digest, var.postgres_digest] : can(regex("^sha256:[a-f0-9]{64}$", digest))])
      )
      error_message = "Jenkins needs an agent AMI, NAT, a valid SSM path and five ECR tool digests."
    }
  }
}

locals {
  zones    = { for i, zone in var.zones : tostring(i) => zone }
  registry = "${var.account_id}.dkr.ecr.${var.region}.amazonaws.com"
  repo     = "arn:aws:ecr:${var.region}:${var.account_id}:repository/framelab"
  pull     = ["ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
}

variable "allow_teardown" {
  description = "Allow permanent removal of this dedicated stack and its data during destroy."
  type        = bool
  default     = false
}

output "cleanup_scope" {
  value = {
    disposable = var.allow_teardown
    account    = var.account_id
    region     = var.region
    stack      = "infra"
  }
}
