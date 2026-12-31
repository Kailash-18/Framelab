resource "aws_iam_role" "app" {
  depends_on  = [terraform_data.guard]
  name_prefix = "${var.name}-host-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "monitoring_session" {
  count = length(var.monitoring_digests) > 0 ? 1 : 0
  role  = aws_iam_role.app.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "ssm:UpdateInstanceInformation",
        "ssmmessages:CreateControlChannel", "ssmmessages:OpenControlChannel",
        "ssmmessages:CreateDataChannel", "ssmmessages:OpenDataChannel"
      ]
      Resource = "*"
    }]
  })
}

resource "aws_iam_instance_profile" "app" {
  name_prefix = "${var.name}-"
  role        = aws_iam_role.app.name
}

resource "aws_iam_role" "jenkins_controller" {
  count       = var.enable_jenkins ? 1 : 0
  name_prefix = "${var.name}-jenkins-controller-"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ec2.amazonaws.com" } }]
  })
}

resource "aws_iam_role_policy_attachment" "jenkins_controller_ssm" {
  count      = var.enable_jenkins ? 1 : 0
  role       = aws_iam_role.jenkins_controller[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Session Manager's managed policy also grants parameter reads.
resource "aws_iam_role_policy" "controller_no_parameters" {
  count = var.enable_jenkins ? 1 : 0
  role  = aws_iam_role.jenkins_controller[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Deny"
      Action   = ["ssm:GetParameter*", "ssm:GetParametersByPath"]
      Resource = "*"
    }]
  })
}

resource "aws_iam_instance_profile" "jenkins_controller" {
  count       = var.enable_jenkins ? 1 : 0
  name_prefix = "${var.name}-jenkins-controller-"
  role        = aws_iam_role.jenkins_controller[0].name
}

resource "aws_iam_role" "jenkins_agent" {
  count       = var.enable_jenkins ? 1 : 0
  name_prefix = "${var.name}-jenkins-agent-"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ec2.amazonaws.com" } }]
  })
}

resource "aws_iam_role_policy" "jenkins_agent_secret" {
  count = var.enable_jenkins ? 1 : 0
  role  = aws_iam_role.jenkins_agent[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([{
      Effect   = "Allow"
      Action   = ["ssm:GetParameter"]
      Resource = "arn:aws:ssm:${var.region}:${var.account_id}:parameter${var.jenkins_agent_parameter_name}"
      }], var.agent_kms_key_arn == "" ? [] : [{
      Effect   = "Allow"
      Action   = ["kms:Decrypt"]
      Resource = var.agent_kms_key_arn
      Condition = { StringEquals = {
        "kms:ViaService"                      = "ssm.${var.region}.amazonaws.com"
        "kms:EncryptionContext:PARAMETER_ARN" = "arn:aws:ssm:${var.region}:${var.account_id}:parameter${var.jenkins_agent_parameter_name}"
      } }
    }])
  })
}

resource "aws_iam_instance_profile" "jenkins_agent" {
  count       = var.enable_jenkins ? 1 : 0
  name_prefix = "${var.name}-jenkins-agent-"
  role        = aws_iam_role.jenkins_agent[0].name
}

resource "aws_iam_role_policy" "ecr" {
  for_each = merge({ app = concat(["app", "edge"], keys(var.monitoring_digests)) }, var.enable_jenkins ? {
    controller = ["controller"]
    agent      = ["agent", "app", "edge", "postgres", "python", "terraform"]
  } : {})
  role = each.key == "app" ? aws_iam_role.app.id : (each.key == "agent" ? aws_iam_role.jenkins_agent[0].id : aws_iam_role.jenkins_controller[0].id)
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      { Effect = "Allow", Action = ["ecr:GetAuthorizationToken"], Resource = "*" },
      { Effect = "Allow", Action = local.pull, Resource = [for name in each.value : "${local.repo}/${name}"] }
      ], each.key == "agent" ? [{
        Effect   = "Allow"
        Action   = ["ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:DescribeImages"]
        Resource = "${local.repo}/app"
    }] : [])
  })
}
