resource "aws_iam_role_policy" "metrics" {
  count = var.queue_scaling ? 1 : 0
  role  = aws_iam_role.app.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "cloudwatch:PutMetricData"
      Resource  = "*"
      Condition = { StringEquals = { "cloudwatch:namespace" = "FrameLab" } }
    }]
  })
}

resource "aws_autoscaling_policy" "jobs" {
  count                  = var.queue_scaling ? 1 : 0
  name                   = "${var.name}-jobs"
  autoscaling_group_name = aws_autoscaling_group.app.name
  policy_type            = "TargetTrackingScaling"
  target_tracking_configuration {
    customized_metric_specification {
      namespace   = "FrameLab"
      metric_name = "JobsPerWorker"
      statistic   = "Average"
      metric_dimension {
        name  = "Project"
        value = var.name
      }
    }
    target_value = 8
  }
}
