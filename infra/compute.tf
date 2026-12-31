resource "aws_instance" "bastion" {
  count                       = var.enable_bastion ? 1 : 0
  ami                         = var.bastion_ami
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.public["0"].id
  key_name                    = var.ssh_key_name
  vpc_security_group_ids      = [aws_security_group.jump[0].id]
  associate_public_ip_address = true
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  root_block_device {
    encrypted   = true
    volume_type = "gp3"
  }
  tags = { Name = "${var.name}-bastion" }
}

resource "aws_launch_template" "app" {
  name_prefix   = "${var.name}-app-"
  image_id      = var.app_ami
  instance_type = var.instance_type
  key_name      = var.enable_bastion ? var.ssh_key_name : null
  iam_instance_profile { name = aws_iam_instance_profile.app.name }
  network_interfaces {
    associate_public_ip_address = false
    security_groups             = [aws_security_group.app.id]
  }
  user_data = base64encode(templatefile("${path.module}/boot.sh.tftpl", {
    minimum_hosts  = local.minimum_hosts
    monitoring     = var.monitoring_digests
    archive        = local.archive
    block_minutes  = var.metrics_block_minutes
    storage_role   = local.archive ? aws_iam_role.storage[0].arn : ""
    logs_bucket    = local.archive ? aws_s3_bucket.telemetry["logs"].bucket : ""
    metrics_bucket = local.archive ? aws_s3_bucket.telemetry["metrics"].bucket : ""
    app_sg         = aws_security_group.app.id
    queue_scaling  = var.queue_scaling
    registry       = local.registry
    region         = var.region
    app            = var.app_digest
    edge           = var.edge_digest
    compose        = base64gzip(file("${path.module}/../compose.yaml"))
    override       = base64gzip(file("${path.module}/../deploy/compose.aws.yaml"))
    nginx = base64gzip(replace(file("${path.module}/../edge/nginx.conf"), "# trusted-proxies", join("\n", concat(
      ["real_ip_header X-Forwarded-For;", "real_ip_recursive on;"],
      [for subnet in aws_subnet.public : "set_real_ip_from ${subnet.cidr_block};"],
      [for cidr in var.trusted_proxy_cidrs : "set_real_ip_from ${cidr};"]
    ))))
    db_host = aws_db_instance.ledger.address
    project = var.name
  }))
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      encrypted             = true
      volume_type           = "gp3"
      volume_size           = 24
      delete_on_termination = true
    }
  }
}

resource "aws_autoscaling_group" "app" {
  name_prefix               = "${var.name}-app-"
  min_size                  = local.minimum_hosts
  max_size                  = var.max_hosts
  vpc_zone_identifier       = [for subnet in aws_subnet.private : subnet.id]
  target_group_arns         = [aws_lb_target_group.app.arn]
  health_check_type         = "ELB"
  health_check_grace_period = 1500
  default_instance_warmup   = 180
  launch_template {
    id      = aws_launch_template.app.id
    version = aws_launch_template.app.latest_version
  }
  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 100
      max_healthy_percentage = 200
      auto_rollback          = true
    }
  }
  tag {
    key                 = "Name"
    value               = "${var.name}-app"
    propagate_at_launch = true
  }
  depends_on = [
    aws_iam_role_policy.archive_host, aws_iam_role_policy.storage, aws_vpc_security_group_ingress_rule.peer, aws_vpc_security_group_egress_rule.peer,
    aws_s3_bucket_public_access_block.telemetry, aws_s3_bucket_policy.tls, aws_s3_bucket_server_side_encryption_configuration.telemetry,
    aws_lb_listener_rule.hostname, aws_iam_role_policy.metrics, aws_iam_role_policy.database_passwords, aws_vpc_security_group_egress_rule.postgres, aws_vpc_security_group_ingress_rule.postgres,
    aws_iam_role_policy.ecr, aws_route.egress, aws_vpc_endpoint.s3, aws_route_table_association.public,
    aws_route_table_association.private,
    aws_vpc_security_group_egress_rule.updates
  ]
}

resource "aws_autoscaling_policy" "cpu" {
  name                   = "${var.name}-cpu"
  autoscaling_group_name = aws_autoscaling_group.app.name
  policy_type            = "TargetTrackingScaling"
  target_tracking_configuration {
    predefined_metric_specification { predefined_metric_type = "ASGAverageCPUUtilization" }
    target_value = 60
  }
}

resource "aws_instance" "jenkins_controller" {
  count                       = var.enable_jenkins ? 1 : 0
  ami                         = var.app_ami
  instance_type               = var.jenkins_controller_type
  subnet_id                   = aws_subnet.private["0"].id
  associate_public_ip_address = false
  vpc_security_group_ids      = [aws_security_group.jenkins_controller[0].id]
  iam_instance_profile        = aws_iam_instance_profile.jenkins_controller[0].name
  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/jenkins-controller.sh.tftpl", {
    registry = local.registry
    region   = var.region
    image    = "${local.registry}/framelab/controller@${var.controller_digest}"
  })
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 32
  }
  depends_on = [aws_route.egress, aws_route_table_association.private, aws_route_table_association.public, aws_iam_role_policy.ecr, aws_vpc_security_group_egress_rule.jenkins_controller_https, aws_iam_role_policy_attachment.jenkins_controller_ssm, aws_iam_role_policy.controller_no_parameters]
  tags       = { Name = "${var.name}-jenkins-controller" }
}

resource "aws_instance" "jenkins_agent" {
  count                       = var.enable_jenkins ? 1 : 0
  ami                         = var.jenkins_agent_ami
  instance_type               = var.jenkins_agent_type
  subnet_id                   = aws_subnet.private["0"].id
  associate_public_ip_address = false
  vpc_security_group_ids      = [aws_security_group.jenkins_agent[0].id]
  iam_instance_profile        = aws_iam_instance_profile.jenkins_agent[0].name
  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/jenkins-agent.sh.tftpl", {
    postgres      = var.postgres_digest
    controller_ip = aws_instance.jenkins_controller[0].private_ip
    region        = var.region
    parameter     = var.jenkins_agent_parameter_name
    registry      = local.registry
    image         = "${local.registry}/framelab/agent@${var.agent_digest}"
    python        = var.python_digest
    terraform     = var.terraform_digest
    edge          = var.edge_digest
  })
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 24
  }
  depends_on = [
    aws_route.egress,
    aws_iam_role_policy.jenkins_agent_secret,
    aws_vpc_security_group_egress_rule.jenkins_agent_https
  ]
  tags = { Name = "${var.name}-jenkins-agent" }
}
