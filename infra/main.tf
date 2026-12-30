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
        can(regex("^[a-z0-9][a-z0-9.-]{2,62}$", var.release_bucket)) &&
        can(regex("^[a-f0-9]{64}$", var.release_sha256))
      )
      error_message = "Check account, zones, hostname, AMI, certificate, allowlist and release digest."
    }
    precondition {
      condition = !var.enable_bastion || (
        can(cidrnetmask(var.admin_cidr)) && endswith(var.admin_cidr, "/32") &&
        var.ssh_key_name != "" && can(regex("^ami-([a-f0-9]{8}|[a-f0-9]{17})$", var.bastion_ami))
      )
      error_message = "Bastion needs a trusted /32, a key pair and a dedicated AMI."
    }
  }
}

locals {
  zones       = { for i, zone in var.zones : tostring(i) => zone }
  release     = "releases/${var.release_sha256}.tar.gz"
  release_arn = "arn:aws:s3:::${var.release_bucket}/${local.release}"
}
