terraform {
  required_version = ">= 1.6, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region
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
        length(var.allowed_https) > 0 && startswith(var.certificate_arn, "arn:aws:acm:") &&
        can(regex("^ami-[a-f0-9]+$", var.app_ami)) &&
        can(regex("^[a-z0-9][a-z0-9.-]{2,62}$", var.release_bucket)) &&
        can(regex("^[a-f0-9]{64}$", var.release_sha256))
      )
      error_message = "Provide a trusted AMI, certificate, source ranges and verified release."
    }
    precondition {
      condition = !var.enable_bastion || (
        can(cidrnetmask(var.admin_cidr)) && endswith(var.admin_cidr, "/32") &&
        var.ssh_key_name != "" && var.bastion_ami != ""
      )
      error_message = "Bastion needs a trusted /32, a key pair and a dedicated AMI."
    }
  }
}

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  zones   = { for i in range(2) : tostring(i) => data.aws_availability_zones.available.names[i] }
  release = "releases/${var.release_sha256}.tar.gz"
}

resource "aws_vpc" "main" {
  depends_on           = [terraform_data.guard]
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
}

resource "aws_subnet" "public" {
  for_each                = local.zones
  vpc_id                  = aws_vpc.main.id
  availability_zone       = each.value
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, tonumber(each.key))
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.name}-edge-${each.key}" }
}

resource "aws_subnet" "private" {
  for_each                = local.zones
  vpc_id                  = aws_vpc.main.id
  availability_zone       = each.value
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, 10 + tonumber(each.key))
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.name}-private-${each.key}" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
}

resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
}

resource "aws_route_table_association" "private" {
  for_each       = aws_subnet.private
  subnet_id      = each.value.id
  route_table_id = aws_route_table.private.id
}

resource "aws_eip" "nat" {
  count  = var.enable_nat ? 1 : 0
  domain = "vpc"
}

resource "aws_nat_gateway" "main" {
  count         = var.enable_nat ? 1 : 0
  allocation_id = aws_eip.nat[0].id
  subnet_id     = aws_subnet.public["0"].id
  depends_on    = [aws_internet_gateway.main]
}

resource "aws_route" "egress" {
  count                  = var.enable_nat ? 1 : 0
  route_table_id         = aws_route_table.private.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.main[0].id
}

resource "aws_vpc_endpoint" "s3" {
  vpc_id          = aws_vpc.main.id
  service_name    = "com.amazonaws.${var.region}.s3"
  route_table_ids = [aws_route_table.private.id]
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow", Principal = "*", Action = "s3:GetObject"
      Resource = "arn:aws:s3:::${var.release_bucket}/${local.release}"
    }]
  })
}
