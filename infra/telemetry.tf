locals {
  archive = contains(keys(var.monitoring_digests), "thanos")
  stores  = local.archive ? toset(["logs", "metrics"]) : toset([])
  peer_ports = local.archive ? {
    gossip     = ["tcp", 7946]
    membership = ["udp", 7946]
    loki       = ["tcp", 9095]
    sidecar    = ["tcp", 10901]
  } : {}
}

resource "aws_s3_bucket" "telemetry" {
  for_each      = local.stores
  depends_on    = [terraform_data.guard]
  bucket_prefix = "${var.name}-${each.key}-"
  force_destroy = var.allow_teardown
}

resource "aws_s3_bucket_public_access_block" "telemetry" {
  for_each                = aws_s3_bucket.telemetry
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "telemetry" {
  for_each = aws_s3_bucket.telemetry
  bucket   = each.value.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_policy" "tls" {
  for_each = aws_s3_bucket.telemetry
  bucket   = each.value.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Deny", Principal = "*", Action = "s3:*"
      Resource  = [each.value.arn, "${each.value.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

resource "aws_s3_bucket_lifecycle_configuration" "telemetry" {
  for_each = aws_s3_bucket.telemetry
  bucket   = each.value.id
  rule {
    id     = "bounded-history"
    status = "Enabled"
    filter {}
    expiration { days = 30 }
    abort_incomplete_multipart_upload { days_after_initiation = 1 }
  }
}

# Only the host assumes this role. The storage processes receive temporary
# credentials with no permissions to read application secrets or pull images.
resource "aws_iam_role" "storage" {
  count       = local.archive ? 1 : 0
  name_prefix = "${var.name}-storage-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow", Action = "sts:AssumeRole"
      Principal = { AWS = aws_iam_role.app.arn }
    }]
  })
}

resource "aws_iam_role_policy" "storage" {
  count = local.archive ? 1 : 0
  role  = aws_iam_role.storage[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:ListBucket", "s3:GetBucketLocation", "s3:ListBucketMultipartUploads"]
      Resource = [for b in aws_s3_bucket.telemetry : b.arn]
      }, {
      Effect   = "Allow"
      Action   = ["s3:GetObject", "s3:PutObject", "s3:AbortMultipartUpload", "s3:ListMultipartUploadParts"]
      Resource = [for b in aws_s3_bucket.telemetry : "${b.arn}/*"]
      }, {
      Effect   = "Allow", Action = "s3:DeleteObject"
      Resource = "${aws_s3_bucket.telemetry["logs"].arn}/*"
    }]
  })
}

resource "aws_iam_role_policy" "archive_host" {
  count = local.archive ? 1 : 0
  role  = aws_iam_role.app.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow", Action = "sts:AssumeRole", Resource = aws_iam_role.storage[0].arn
      }, {
      Effect    = "Allow", Action = "ec2:DescribeInstances", Resource = "*"
      Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
    }]
  })
}

resource "aws_vpc_security_group_ingress_rule" "peer" {
  for_each                     = local.peer_ports
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = each.value[0]
  from_port                    = each.value[1]
  to_port                      = each.value[1]
}

resource "aws_vpc_security_group_egress_rule" "peer" {
  for_each                     = local.peer_ports
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = each.value[0]
  from_port                    = each.value[1]
  to_port                      = each.value[1]
}

output "telemetry_buckets" {
  value = { for name, b in aws_s3_bucket.telemetry : name => b.id }
}
