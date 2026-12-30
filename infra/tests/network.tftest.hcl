# Plan only. These example IDs are fictional and the AWS provider is mocked.
mock_provider "aws" {}

variables {
  enable_deployment = true
  account_id        = "123456789012"
  region            = "ap-south-1"
  zones             = ["ap-south-1a", "ap-south-1b"]
  app_ami           = "ami-0123456789abcdef0"
  hostname          = "studio.example.com"
  allowed_https     = ["192.0.2.8/32"]
  certificate_arn   = "arn:aws:acm:ap-south-1:123456789012:certificate/12345678-1234-1234-1234-123456789abc"
  release_bucket    = "framelab-fixture-example"
  release_sha256    = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
}

run "private_by_default" {
  command = plan

  assert {
    condition = (
      length(aws_subnet.public) == 2 && length(aws_subnet.private) == 2 &&
      alltrue([for subnet in aws_subnet.private : !subnet.map_public_ip_on_launch]) &&
      !aws_instance.app.associate_public_ip_address &&
      length(aws_nat_gateway.main) == 0 && length(aws_route.egress) == 0 &&
      length(aws_instance.bastion) == 0 && length(aws_vpc_security_group_ingress_rule.ssh) == 0
    )
    error_message = "The base profile must not expose SSH, public app addresses or a NAT path."
  }

  assert {
    condition = (
      aws_instance.app.metadata_options[0].http_tokens == "required" &&
      aws_ebs_volume.data.encrypted && aws_instance.app.root_block_device[0].encrypted &&
      aws_lb_listener.tls.protocol == "HTTPS" &&
      aws_lb_listener.tls.default_action[0].type == "fixed-response" &&
      aws_vpc_security_group_ingress_rule.from_alb.from_port == 8080
    )
    error_message = "Storage, metadata or listener policy regressed."
  }
}

run "optional_admin_and_egress" {
  command = plan
  variables {
    enable_bastion = true
    bastion_ami    = "ami-1234567890abcdef0"
    admin_cidr     = "192.0.2.1/32"
    ssh_key_name   = "fixture-key"
    enable_nat     = true
  }
  assert {
    condition = (
      length(aws_instance.bastion) == 1 && length(aws_nat_gateway.main) == 1 &&
      length(aws_route.egress) == 1 && length(aws_vpc_security_group_egress_rule.updates) == 1 &&
      aws_vpc_security_group_ingress_rule.admin[0].cidr_ipv4 == var.admin_cidr &&
      aws_vpc_security_group_ingress_rule.ssh[0].to_port == 22
    )
    error_message = "Admin and outbound access must follow their opt-in flags."
  }
}

run "reject_open_listener" {
  command = plan
  variables {
    allowed_https = ["0.0.0.0/0"]
  }
  expect_failures = [var.allowed_https]
}

run "reject_wide_ssh" {
  command = plan
  variables {
    enable_bastion = true
    admin_cidr     = "192.0.2.0/24"
    ssh_key_name   = "fixture-key"
    bastion_ami    = "ami-1234567890abcdef0"
  }
  expect_failures = [terraform_data.guard]
}

run "reject_unapproved_deploy" {
  command = plan
  variables {
    enable_deployment = false
  }
  expect_failures = [terraform_data.guard]
}
