# Foxtrail: one task with two containers from the same image, foxtrail and
# its zoekt search sidecar, sharing /data on EFS.

locals {
  # Plain settings (docs/configuration.md). Optional ones are
  # passed only when set.
  foxtrail_environment = merge(
    {
      FOXTRAIL_PUBLIC_URL          = local.public_url
      FOXTRAIL_GITHUB_APP_ID       = var.github_app_id
      FOXTRAIL_INITIAL_ADMIN_EMAIL = var.initial_admin_email
      FOXTRAIL_AUTH_MODE           = var.auth_mode
      FOXTRAIL_DEVLAKE_URL         = "http://devlake.${local.namespace}:8080"
      FOXTRAIL_ZOEKT_URL           = "http://127.0.0.1:6070"
      FOXTRAIL_DATA_DIR            = "/data"
      FOXTRAIL_PORT                = "8000"
      CTAGS_COMMAND                = "/usr/bin/universal-ctags"
      FOXTRAIL_SCHEDULER_ENABLED   = "true"
      FOXTRAIL_DEVLAKE_SCHEMA      = var.devlake_schema
    },
    {
      for name, value in {
        FOXTRAIL_OIDC_ISSUER            = var.auth_mode == "microsoft" ? var.oidc_issuer : null
        FOXTRAIL_OIDC_CLIENT_ID         = var.auth_mode == "microsoft" ? var.oidc_client_id : null
        FOXTRAIL_MODEL_BASE_URL         = var.model_base_url
        FOXTRAIL_MODEL_ID               = var.model_id
        FOXTRAIL_ALTERNATE_HOST         = var.alternate_host
        FOXTRAIL_DELIVERY_COLLECT_CRON  = var.delivery_collect_cron
        FOXTRAIL_DELIVERY_SYNC_MINUTES  = var.delivery_sync_minutes == null ? null : tostring(var.delivery_sync_minutes)
        FOXTRAIL_USAGE_RETENTION_DAYS   = var.usage_retention_days == null ? null : tostring(var.usage_retention_days)
        FOXTRAIL_PRODUCTS_ENABLED       = var.products_enabled == null ? null : tostring(var.products_enabled)
        FOXTRAIL_AI_ATTRIBUTION_ENABLED = var.ai_attribution_enabled == null ? null : tostring(var.ai_attribution_enabled)
      } : name => value if value != null
    },
    var.environment,
  )

  # Secret settings, read from the Secrets Manager secrets by JSON key:
  # secret_arn, and provided_secret_arn when set.
  foxtrail_secrets = concat(
    [for name in var.secret_env_names : { name = name, valueFrom = "${var.secret_arn}:${name}::" }],
    var.provided_secret_arn == null ? [] : [
      for name in var.provided_secret_env_names : { name = name, valueFrom = "${var.provided_secret_arn}:${name}::" }
    ],
  )

  repository_credentials = {
    for key, arn in { repositoryCredentials = var.repository_credentials_arn } :
    key => { credentialsParameter = arn } if arn != null
  }

  # database-init: database/create.sql, run with psql before Foxtrail starts.
  # The script changes nothing but the two role passwords when run again, so
  # it runs at every start. It travels in the environment (no file store
  # needed) and reaches psql on standard input.
  database_init_sql = file("${path.module}/../../charts/foxtrail/files/database/create.sql")

  database_init_containers = var.database_init ? [{
    name      = "database-init"
    image     = var.database_init_image
    essential = false
    command = ["sh", "-c", join(" ", [
      "printf '%s\\n' \"$CREATE_SQL\" |",
      "psql \"$DATABASE_ADMIN_URL\" -v foxtrail_password=\"$FOXTRAIL_DB_PASSWORD\" -v devlake_password=\"$DEVLAKE_DB_PASSWORD\" -f -",
    ])]
    environment = [{ name = "CREATE_SQL", value = local.database_init_sql }]
    secrets = [
      for name in ["DATABASE_ADMIN_URL", "FOXTRAIL_DB_PASSWORD", "DEVLAKE_DB_PASSWORD"] :
      { name = name, valueFrom = "${var.secret_arn}:${name}::" }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.foxtrail.name
        awslogs-region        = local.region
        awslogs-stream-prefix = "database-init"
      }
    }
  }] : []

  foxtrail_containers = concat(local.database_init_containers, [
    merge({
      name      = "foxtrail"
      image     = local.image
      essential = true
      user      = "1000:1000"
      # No command: the image migrates the database, then serves on 8000.
      portMappings = [{ name = "http", containerPort = 8000, protocol = "tcp" }]
      environment  = [for name in sort(keys(local.foxtrail_environment)) : { name = name, value = local.foxtrail_environment[name] }]
      secrets      = local.foxtrail_secrets
      mountPoints  = [{ sourceVolume = "data", containerPath = "/data", readOnly = false }]
      dependsOn = concat(
        [{ containerName = "zoekt", condition = "START" }],
        var.database_init ? [{ containerName = "database-init", condition = "SUCCESS" }] : [],
      )
      # Checks only that the process serves (not the database or zoekt). The
      # service's grace period covers the migration at start.
      healthCheck = {
        command     = ["CMD", "wget", "-q", "-O", "/dev/null", "http://localhost:8000${var.liveness_path}"]
        interval    = 30
        timeout     = 5
        retries     = 3
        startPeriod = 300
      }
      stopTimeout = 60
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.foxtrail.name
          awslogs-region        = local.region
          awslogs-stream-prefix = "foxtrail"
        }
      }
    }, local.repository_credentials),
    merge({
      name      = "zoekt"
      image     = local.image
      essential = true
      user      = "1000:1000"
      # The image's entrypoint runs any command it is given. zoekt listens on
      # the loopback address only: nothing outside the task reaches it.
      command           = ["zoekt-webserver", "-index", "/data/index", "-listen", "127.0.0.1:6070", "-rpc", "-html=false"]
      memoryReservation = var.zoekt_memory_reservation
      mountPoints       = [{ sourceVolume = "data", containerPath = "/data", readOnly = false }]
      healthCheck = {
        command     = ["CMD", "wget", "-q", "-O", "/dev/null", "http://127.0.0.1:6070/healthz"]
        interval    = 30
        timeout     = 10
        retries     = 3
        startPeriod = 60
      }
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.foxtrail.name
          awslogs-region        = local.region
          awslogs-stream-prefix = "zoekt"
        }
      }
    }, local.repository_credentials),
  ])
}

resource "aws_ecs_task_definition" "foxtrail" {
  family                   = var.name
  requires_compatibilities = local.requires_compatibilities
  network_mode             = "awsvpc"
  cpu                      = local.foxtrail_cpu
  memory                   = local.foxtrail_memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.foxtrail_task.arn

  # The image is linux/amd64 only.
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  volume {
    name = "data"
    efs_volume_configuration {
      file_system_id     = aws_efs_file_system.data.id
      transit_encryption = "ENABLED"
      authorization_config {
        access_point_id = aws_efs_access_point.data.id
        iam             = "ENABLED"
      }
    }
  }

  container_definitions = jsonencode(local.foxtrail_containers)
  tags                  = var.tags
}

resource "aws_ecs_service" "foxtrail" {
  name             = var.name
  cluster          = local.cluster_arn
  task_definition  = aws_ecs_task_definition.foxtrail.arn
  launch_type      = local.launch_type
  platform_version = local.platform_version

  dynamic "capacity_provider_strategy" {
    for_each = local.capacity_provider
    content {
      capacity_provider = capacity_provider_strategy.value
      weight            = 1
    }
  }

  # On EC2, fill one instance before starting another.
  dynamic "ordered_placement_strategy" {
    for_each = local.fargate ? [] : ["memory"]
    content {
      type  = "binpack"
      field = ordered_placement_strategy.value
    }
  }

  # Exactly one copy, and the old one stops before the new one starts: every
  # Foxtrail process runs the sync runner, whose one-sync-at-a-time lock is
  # held in the process. An upgrade has a short outage while it migrates.
  desired_count                      = 1
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100
  health_check_grace_period_seconds  = var.health_check_grace_seconds

  # Stops a failing deployment, but never rolls back by itself: rolling back
  # onto a database the new version migrated is what docs/operations.md warns about.
  deployment_circuit_breaker {
    enable   = true
    rollback = false
  }

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.foxtrail.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.foxtrail.arn
    container_name   = "foxtrail"
    container_port   = 8000
  }

  propagate_tags = "SERVICE"
  tags           = var.tags

  depends_on = [aws_lb_listener.https, aws_efs_mount_target.data, aws_ecs_cluster_capacity_providers.ec2]
}
