variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

resource "aws_db_subnet_group" "ledger" {
  name_prefix = "${var.name}-"
  subnet_ids  = [for subnet in aws_subnet.private : subnet.id]
}

resource "aws_security_group" "ledger" {
  vpc_id      = aws_vpc.main.id
  name_prefix = "${var.name}-db-"
  description = "PostgreSQL from application instances only"
}

resource "aws_vpc_security_group_ingress_rule" "postgres" {
  security_group_id            = aws_security_group.ledger.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_vpc_security_group_egress_rule" "postgres" {
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.ledger.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_db_instance" "ledger" {
  identifier                  = "${var.name}-ledger"
  engine                      = "postgres"
  engine_version              = "16"
  instance_class              = var.db_instance_class
  allocated_storage           = 20
  storage_type                = "gp3"
  storage_encrypted           = true
  db_name                     = "framelab"
  username                    = "framelab_admin"
  manage_master_user_password = true
  db_subnet_group_name        = aws_db_subnet_group.ledger.name
  vpc_security_group_ids      = [aws_security_group.ledger.id]
  publicly_accessible         = false
  multi_az                    = var.enable_ha
  backup_retention_period     = 7
  deletion_protection         = !var.allow_teardown
  delete_automated_backups    = true
  skip_final_snapshot         = var.allow_teardown
  final_snapshot_identifier   = var.allow_teardown ? null : "${var.name}-ledger-final"
}

output "database_host" {
  value = aws_db_instance.ledger.address
}

resource "aws_iam_role_policy" "database_passwords" {
  role = aws_iam_role.app.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "ssm:GetParameter"
      Resource = [for path in ["db/api", "db/worker", "app/env"] : "arn:aws:ssm:${var.region}:${var.account_id}:parameter/${var.name}/${path}"]
    }]
  })
}
