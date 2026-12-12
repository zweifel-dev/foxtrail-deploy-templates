# Optional OpenTelemetry Collector, found in the VPC as
# collector.<namespace>:4318 (HTTP) and :4317 (gRPC). Its configuration is one
# of the files in collector/, passed in the environment, so no file store is
# needed. It sends to Foxtrail's public address.

locals {
  collector_files = {
    foxtrail = "foxtrail.yaml"
    datadog  = "foxtrail-datadog.yaml"
    newrelic = "foxtrail-newrelic.yaml"
  }
  collector_config_text = file("${path.module}/../../collector/${local.collector_files[var.collector_config]}")

  collector_vendor_secret = {
    foxtrail = []
    datadog  = ["DD_API_KEY"]
    newrelic = ["NEW_RELIC_LICENSE_KEY"]
  }
  collector_secret_names = concat(["FOXTRAIL_OTEL_TOKEN"], local.collector_vendor_secret[var.collector_config])

  collector_environment = merge(var.collector_environment, {
    FOXTRAIL_PUBLIC_URL = local.public_url
    OTEL_CONFIG         = local.collector_config_text
  })
}

resource "aws_ecs_task_definition" "collector" {
  count = var.collector_enabled ? 1 : 0

  family                   = "${var.name}-collector"
  requires_compatibilities = local.requires_compatibilities
  network_mode             = "awsvpc"
  cpu                      = var.collector_cpu
  memory                   = var.collector_memory
  execution_role_arn       = aws_iam_role.execution.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode([{
    name                   = "collector"
    image                  = var.collector_image
    essential              = true
    command                = ["--config=env:OTEL_CONFIG"]
    readonlyRootFilesystem = true
    portMappings = [
      { name = "otlp-grpc", containerPort = 4317, protocol = "tcp" },
      { name = "otlp-http", containerPort = 4318, protocol = "tcp" },
    ]
    environment = [for name in sort(keys(local.collector_environment)) : { name = name, value = local.collector_environment[name] }]
    secrets     = [for name in local.collector_secret_names : { name = name, valueFrom = "${var.collector_secret_arn}:${name}::" }]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.collector[0].name
        awslogs-region        = local.region
        awslogs-stream-prefix = "collector"
      }
    }
  }])

  tags = var.tags
}

resource "aws_ecs_service" "collector" {
  count = var.collector_enabled ? 1 : 0

  name             = "${var.name}-collector"
  cluster          = local.cluster_arn
  task_definition  = aws_ecs_task_definition.collector[0].arn
  launch_type      = local.launch_type
  platform_version = local.platform_version

  dynamic "capacity_provider_strategy" {
    for_each = local.capacity_provider
    content {
      capacity_provider = capacity_provider_strategy.value
      weight            = 1
    }
  }

  dynamic "ordered_placement_strategy" {
    for_each = local.fargate ? [] : ["memory"]
    content {
      type  = "binpack"
      field = ordered_placement_strategy.value
    }
  }

  desired_count                      = 1
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.collector[0].id]
    assign_public_ip = false
  }

  service_registries {
    registry_arn = aws_service_discovery_service.collector[0].arn
  }

  propagate_tags = "SERVICE"
  tags           = var.tags

  depends_on = [aws_ecs_cluster_capacity_providers.ec2]
}
