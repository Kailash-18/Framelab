terraform {
  required_version = ">= 1.10, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

variable "account_id" {
  type = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Specify the target AWS account ID."
  }
}

variable "region" {
  type    = string
  default = "ap-south-1"
}

provider "aws" {
  region              = var.region
  allowed_account_ids = [var.account_id]
}

resource "aws_ecr_repository" "image" {
  for_each             = toset(["app", "edge", "postgres", "controller", "agent", "python", "terraform", "prometheus", "alertmanager", "grafana", "node-exporter", "fluent-bit", "loki", "thanos"])
  name                 = "framelab/${each.key}"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = var.allow_teardown
  image_scanning_configuration {
    scan_on_push = true
  }
  encryption_configuration {
    encryption_type = "AES256"
  }
}

output "repositories" {
  value = { for k, repo in aws_ecr_repository.image : k => repo.repository_url }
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
    stack      = "registry"
  }
}
