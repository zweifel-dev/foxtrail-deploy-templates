# Apache DevLake: one task, found by Foxtrail as devlake.<namespace>:8080.
# Never behind the load balancer: its API has no authentication.

resource "aws_ecs_task_definition" "devlake" {
  family                   = "${var.name}-devlake"
  requires_compatibilities = local.requires_compatibilities
  network_mode             = "awsvpc"
  cpu                      = local.devlake_cpu
  memory                   = local.devlake_memory
  execution_role_arn       = aws_iam_role.execution.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode([{
    name         = "devlake"
    image        = var.devlake_image
    essential    = true
    portMappings = [{ name = "http", containerPort = 8080, protocol = "tcp" }]
    environment = [
      { name = "PLUGIN_DIR", value = "bin/plugins" },
      { name = "REMOTE_PLUGIN_DIR", value = "python/plugins" },
      { name = "MODE", value = "release" },
      { name = "LOGGING_DIR", value = "/app/logs" },
      { name = "TZ", value = "UTC" },
    ]
    # DB_URL: postgres://foxtrail_devlake:<password>@<host>:5432/foxtrail?sslmode=require&search_path=devlake
    # ENCRYPTION_SECRET encrypts the tool tokens DevLake stores: never change it.
    secrets = [
      { name = "DB_URL", valueFrom = "${var.devlake_secret_arn}:DB_URL::" },
      { name = "ENCRYPTION_SECRET", valueFrom = "${var.devlake_secret_arn}:ENCRYPTION_SECRET::" },
    ]
    healthCheck = {
      command     = ["CMD", "curl", "-fsS", "-o", "/dev/null", "http://localhost:8080/version"]
      interval    = 30
      timeout     = 5
      retries     = 3
      startPeriod = 300
    }
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.devlake.name
        awslogs-region        = local.region
        awslogs-stream-prefix = "devlake"
      }
    }
  }])

  tags = var.tags
}

resource "aws_ecs_service" "devlake" {
  name             = "${var.name}-devlake"
  cluster          = local.cluster_arn
  task_definition  = aws_ecs_task_definition.devlake.arn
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
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100

  deployment_circuit_breaker {
    enable   = true
    rollback = false
  }

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.devlake.id]
    assign_public_ip = false
  }

  service_registries {
    registry_arn = aws_service_discovery_service.devlake.arn
  }

  propagate_tags = "SERVICE"
  tags           = var.tags

  depends_on = [aws_ecs_cluster_capacity_providers.ec2]
}
