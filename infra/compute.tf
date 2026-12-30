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

resource "aws_instance" "app" {
  ami                         = var.app_ami
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.private["0"].id
  associate_public_ip_address = false
  vpc_security_group_ids      = [aws_security_group.app.id]
  iam_instance_profile        = aws_iam_instance_profile.app.name
  key_name                    = var.enable_bastion ? var.ssh_key_name : null
  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/boot.sh.tftpl", {
    bucket    = var.release_bucket
    key       = local.release
    region    = var.region
    digest    = var.release_sha256
    volume_id = replace(aws_ebs_volume.data.id, "-", "")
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
    aws_iam_role_policy.artifact,
    aws_route_table_association.private,
    aws_vpc_security_group_egress_rule.release
  ]
  tags = { Name = "${var.name}-app" }
}

resource "aws_ebs_volume" "data" {
  availability_zone = aws_subnet.private["0"].availability_zone
  type              = "gp3"
  size              = var.state_gib
  encrypted         = true
  tags              = { Name = "${var.name}-state" }
}

resource "aws_volume_attachment" "data" {
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.data.id
  instance_id = aws_instance.app.id
}

resource "aws_lb" "edge" {
  name                       = "${var.name}-edge"
  load_balancer_type         = "application"
  internal                   = false
  drop_invalid_header_fields = true
  security_groups            = [aws_security_group.edge.id]
  subnets                    = [for subnet in aws_subnet.public : subnet.id]
  depends_on                 = [aws_route_table_association.public]
}

resource "aws_lb_target_group" "app" {
  name_prefix = "frame-"
  port        = 8080
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main.id
  health_check {
    path                = "/health"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_target_group_attachment" "app" {
  target_group_arn = aws_lb_target_group.app.arn
  target_id        = aws_instance.app.id
  port             = 8080
}

resource "aws_lb_listener" "tls" {
  load_balancer_arn = aws_lb.edge.arn
  port              = 443
  protocol          = "HTTPS"
  certificate_arn   = var.certificate_arn
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

output "alb_dns" {
  value = aws_lb.edge.dns_name
}
output "private_address" {
  value = aws_instance.app.private_ip
}
output "jump_address" {
  value = try(aws_instance.bastion[0].public_ip, null)
}

