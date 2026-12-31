resource "aws_security_group" "edge" {
  vpc_id      = aws_vpc.main.id
  name_prefix = "${var.name}-alb-"
  description = "HTTPS from trusted sources only"
}

resource "aws_security_group" "app" {
  vpc_id      = aws_vpc.main.id
  name_prefix = "${var.name}-app-"
  description = "Private app, ALB traffic and optional jump host only"
}

resource "aws_vpc_security_group_ingress_rule" "https" {
  for_each          = var.allowed_https
  security_group_id = aws_security_group.edge.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_egress_rule" "to_app" {
  security_group_id            = aws_security_group.edge.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

resource "aws_vpc_security_group_ingress_rule" "from_alb" {
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.edge.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

resource "aws_vpc_security_group_egress_rule" "updates" {
  count             = var.enable_nat ? 1 : 0
  security_group_id = aws_security_group.app.id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_security_group" "jump" {
  count       = var.enable_bastion ? 1 : 0
  name_prefix = "${var.name}-jump-"
  vpc_id      = aws_vpc.main.id
  description = "SSH from one administrator"
}

resource "aws_vpc_security_group_ingress_rule" "admin" {
  count             = var.enable_bastion ? 1 : 0
  security_group_id = aws_security_group.jump[0].id
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_ipv4         = var.admin_cidr
}

resource "aws_vpc_security_group_egress_rule" "jump" {
  count                        = var.enable_bastion ? 1 : 0
  security_group_id            = aws_security_group.jump[0].id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_ingress_rule" "ssh" {
  count                        = var.enable_bastion ? 1 : 0
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.jump[0].id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_security_group" "jenkins_controller" {
  count       = var.enable_jenkins ? 1 : 0
  vpc_id      = aws_vpc.main.id
  name_prefix = "${var.name}-jenkins-controller-"
  description = "Private Jenkins controller - only the private agent can reach its inbound agent port."
}

resource "aws_security_group" "jenkins_agent" {
  count       = var.enable_jenkins ? 1 : 0
  vpc_id      = aws_vpc.main.id
  name_prefix = "${var.name}-jenkins-agent-"
  description = "Private build agent - no inbound network access."
}

resource "aws_vpc_security_group_egress_rule" "jenkins_controller_https" {
  count             = var.enable_jenkins ? 1 : 0
  security_group_id = aws_security_group.jenkins_controller[0].id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_ingress_rule" "jenkins_from_agent_remoting" {
  count                        = var.enable_jenkins ? 1 : 0
  security_group_id            = aws_security_group.jenkins_controller[0].id
  referenced_security_group_id = aws_security_group.jenkins_agent[0].id
  ip_protocol                  = "tcp"
  from_port                    = 50000
  to_port                      = 50000
}

resource "aws_vpc_security_group_egress_rule" "jenkins_agent_to_controller_remoting" {
  count                        = var.enable_jenkins ? 1 : 0
  security_group_id            = aws_security_group.jenkins_agent[0].id
  referenced_security_group_id = aws_security_group.jenkins_controller[0].id
  ip_protocol                  = "tcp"
  from_port                    = 50000
  to_port                      = 50000
}

resource "aws_vpc_security_group_egress_rule" "jenkins_agent_https" {
  count             = var.enable_jenkins ? 1 : 0
  security_group_id = aws_security_group.jenkins_agent[0].id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
