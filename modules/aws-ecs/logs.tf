resource "aws_cloudwatch_log_group" "foxtrail" {
  name              = "/ecs/${var.name}/foxtrail"
  retention_in_days = var.log_retention_days
  tags              = var.tags
}

resource "aws_cloudwatch_log_group" "devlake" {
  name              = "/ecs/${var.name}/devlake"
  retention_in_days = var.log_retention_days
  tags              = var.tags
}

resource "aws_cloudwatch_log_group" "collector" {
  count = var.collector_enabled ? 1 : 0

  name              = "/ecs/${var.name}/collector"
  retention_in_days = var.log_retention_days
  tags              = var.tags
}
