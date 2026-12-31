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
  enable_nat        = true
  edge_digest       = "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  app_digest        = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
}

run "private_app_with_nat" {
  command = plan

  assert {
    condition = (
      length(aws_subnet.public) == 2 && length(aws_subnet.private) == 2 &&
      alltrue([for subnet in aws_subnet.private : !subnet.map_public_ip_on_launch]) &&
      !one(aws_launch_template.app.network_interfaces).associate_public_ip_address && aws_autoscaling_group.app.min_size == 1 && aws_autoscaling_group.app.max_size == 3 && !aws_db_instance.ledger.multi_az && aws_db_instance.ledger.deletion_protection && !aws_db_instance.ledger.skip_final_snapshot &&
      length(aws_nat_gateway.main) == 1 && length(aws_route.egress) == 1 &&
      length(aws_instance.bastion) == 0 && length(aws_vpc_security_group_ingress_rule.ssh) == 0
    )
    error_message = "The base profile must not expose SSH or public app addresses."
  }

  assert {
    condition = (
      aws_launch_template.app.metadata_options[0].http_tokens == "required" &&
      aws_db_instance.ledger.storage_encrypted && one(aws_launch_template.app.block_device_mappings).ebs[0].encrypted &&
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

run "private_monitoring" {
  command = plan
  variables {
    monitoring_digests = { for name in ["alertmanager", "grafana", "node-exporter", "prometheus"] : name => "sha256:${sha256(name)}" }
    instance_type      = "t3.medium"
  }
  assert {
    condition     = !one(aws_launch_template.app.network_interfaces).associate_public_ip_address
    error_message = "Monitoring must not expose an app instance."
  }
}

run "archive_on_existing_hosts" {
  command = plan
  variables {
    monitoring_digests    = { for name in ["alertmanager", "fluent-bit", "grafana", "loki", "node-exporter", "prometheus", "thanos"] : name => "sha256:${sha256(name)}" }
    instance_type         = "m7i-flex.large"
    metrics_block_minutes = 5
    enable_ha             = true
  }
  assert {
    condition = (
      length(aws_s3_bucket.telemetry) == 2 && length(aws_s3_bucket_policy.tls) == 2 &&
      length(aws_s3_bucket_server_side_encryption_configuration.telemetry) == 2 &&
      alltrue([for b in aws_s3_bucket_public_access_block.telemetry : b.block_public_acls && b.ignore_public_acls && b.block_public_policy && b.restrict_public_buckets]) &&
      alltrue([for b in aws_s3_bucket.telemetry : !b.force_destroy]) &&
      aws_launch_template.app.metadata_options[0].http_put_response_hop_limit == 1 &&
      length(aws_vpc_security_group_ingress_rule.peer) == 4 &&
      alltrue([for r in aws_vpc_security_group_ingress_rule.peer : r.cidr_ipv4 == null && r.cidr_ipv6 == null]) &&
      aws_autoscaling_group.app.min_size == 2
    )
    error_message = "S3 telemetry must keep IMDS private and the archive protected."
  }
}

run "lower_cost_aws" {
  command = plan
  variables {
    enable_ha     = false
    max_hosts     = 2
    queue_scaling = false
    instance_type = "m7i-flex.large"
  }
  assert {
    condition = (
      aws_autoscaling_group.app.min_size == 1 && aws_autoscaling_group.app.max_size == 2 &&
      length(aws_nat_gateway.main) == 1 && length(aws_route_table.private) == 1 &&
      aws_vpc_endpoint.s3.vpc_endpoint_type == "Gateway" &&
      aws_vpc_endpoint.s3.service_name == "com.amazonaws.ap-south-1.s3" &&
      !aws_db_instance.ledger.multi_az && !aws_db_instance.ledger.publicly_accessible &&
      length(aws_autoscaling_policy.jobs) == 0 && length(aws_instance.bastion) == 0 &&
      length(aws_instance.jenkins_controller) == 0 && length(aws_instance.jenkins_agent) == 0
    )
    error_message = "Keep the lower-cost profile private with one baseline host and one NAT."
  }
}

run "two_zone_ha" {
  command = plan
  variables {
    enable_ha      = true
    allow_teardown = true
    queue_scaling  = true
    max_hosts      = 2
  }
  assert {
    condition = (
      !aws_db_instance.ledger.deletion_protection && aws_db_instance.ledger.skip_final_snapshot && aws_db_instance.ledger.delete_automated_backups &&
      length(aws_autoscaling_policy.jobs) == 1 &&
      aws_autoscaling_group.app.min_size == 2 && aws_autoscaling_group.app.max_size == 2 &&
      aws_autoscaling_group.app.health_check_type == "ELB" &&
      aws_db_instance.ledger.multi_az && !aws_db_instance.ledger.publicly_accessible &&
      length(aws_nat_gateway.main) == 2 && length(aws_route_table.private) == 2 &&
      length(aws_route.egress) == 2
    )
    error_message = "HA requires two minimum hosts, independent egress and private Multi-AZ RDS."
  }
}
