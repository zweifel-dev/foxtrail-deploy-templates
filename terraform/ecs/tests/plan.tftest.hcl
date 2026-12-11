# Plan-only tests with a mocked AWS provider: no AWS account needed.
# Run from terraform/ecs:  terraform init -backend=false && terraform test
#
# The expected Foxtrail settings come from scripts/expected/foxtrail-env.txt,
# the same list the chart's render assertions read.

mock_provider "aws" {
  override_during = plan

  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }
  mock_data "aws_vpc" {
    defaults = { cidr_block = "10.20.0.0/16" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111122223333:role/acme-foxtrail-mock" }
  }
  mock_resource "aws_efs_file_system" {
    defaults = {
      id  = "fs-0123abcd"
      arn = "arn:aws:elasticfilesystem:us-east-1:111122223333:file-system/fs-0123abcd"
    }
  }
  mock_resource "aws_efs_access_point" {
    defaults = {
      id  = "fsap-0123abcd"
      arn = "arn:aws:elasticfilesystem:us-east-1:111122223333:access-point/fsap-0123abcd"
    }
  }
  mock_resource "aws_ecs_cluster" {
    defaults = { arn = "arn:aws:ecs:us-east-1:111122223333:cluster/acme-foxtrail" }
  }
  mock_resource "aws_ecs_task_definition" {
    defaults = { arn = "arn:aws:ecs:us-east-1:111122223333:task-definition/acme-foxtrail:1" }
  }
  mock_resource "aws_lb" {
    defaults = { arn = "arn:aws:elasticloadbalancing:us-east-1:111122223333:loadbalancer/app/acme-foxtrail/abc" }
  }
  mock_resource "aws_lb_target_group" {
    defaults = { arn = "arn:aws:elasticloadbalancing:us-east-1:111122223333:targetgroup/acme-foxtrail-app/abc" }
  }
  mock_resource "aws_service_discovery_service" {
    defaults = { arn = "arn:aws:servicediscovery:us-east-1:111122223333:service/srv-abc" }
  }
}

variables {
  name                = "acme-foxtrail"
  vpc_id              = "vpc-0a1b2c3d"
  private_subnet_ids  = ["subnet-0a1", "subnet-0b2"]
  alb_subnet_ids      = ["subnet-0a1", "subnet-0b2"]
  certificate_arn     = "arn:aws:acm:us-east-1:111122223333:certificate/1a2b3c4d-aaaa-bbbb-cccc-0a1b2c3d4e5f"
  public_url          = "https://foxtrail.acme.example.com"
  github_app_id       = "123456"
  initial_admin_email = "platform-admin@acme.example.com"
  secret_arn          = "arn:aws:secretsmanager:us-east-1:111122223333:secret:acme/foxtrail-AbCdEf"
  devlake_secret_arn  = "arn:aws:secretsmanager:us-east-1:111122223333:secret:acme/foxtrail-devlake-AbCdEf"

  # Every secret setting of the password sign-in mode, required and optional.
  secret_env_names = [
    "FOXTRAIL_DATABASE_URL",
    "FOXTRAIL_SESSION_SECRET",
    "FOXTRAIL_LICENSE_KEY",
    "FOXTRAIL_GITHUB_APP_PRIVATE_KEY",
    "FOXTRAIL_INITIAL_ADMIN_PASSWORD",
    "FOXTRAIL_GITHUB_WEBHOOK_SECRET",
    "FOXTRAIL_MODEL_API_KEY",
  ]

  # Parsed lines of scripts/expected/foxtrail-env.txt: [NAME, SOURCE, WHEN].
  expected_env = [
    for line in split("\n", file("../../scripts/expected/foxtrail-env.txt")) :
    split(" ", line) if line != "" && !startswith(line, "#")
  ]
}

run "password_sign_in" {
  command = plan

  # AC-4: plain environment and secrets, exactly the expected settings.
  assert {
    condition = toset([
      for e in one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "foxtrail"]).environment : e.name
      ]) == toset([
      for e in var.expected_env : e[0] if e[1] == "value" && contains(["all", "password"], e[2])
    ])
    error_message = "Foxtrail's plain environment differs from scripts/expected/foxtrail-env.txt (password sign-in)."
  }

  assert {
    condition = toset([
      for s in one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "foxtrail"]).secrets : s.name
      ]) == toset([
      for e in var.expected_env : e[0] if contains(["secret", "optional-secret"], e[1]) && contains(["all", "password"], e[2])
    ])
    error_message = "Foxtrail's secrets differ from scripts/expected/foxtrail-env.txt (password sign-in)."
  }

  assert {
    condition = alltrue([
      for s in one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "foxtrail"]).secrets :
      s.valueFrom == "${var.secret_arn}:${s.name}::"
    ])
    error_message = "Each secret must read the JSON key named as the variable: <arn>:<NAME>::."
  }

  # AC-6
  assert {
    condition     = aws_ecs_task_definition.foxtrail.requires_compatibilities == toset(["FARGATE"]) && aws_ecs_service.foxtrail.launch_type == "FARGATE"
    error_message = "Foxtrail must run on Fargate."
  }

  assert {
    condition     = aws_ecs_task_definition.foxtrail.runtime_platform[0].cpu_architecture == "X86_64"
    error_message = "The image is linux/amd64 only: runtime_platform must be X86_64."
  }

  assert {
    condition     = aws_ecs_service.foxtrail.desired_count == 1
    error_message = "Exactly one Foxtrail task."
  }

  assert {
    condition     = aws_ecs_service.foxtrail.deployment_minimum_healthy_percent == 0 && aws_ecs_service.foxtrail.deployment_maximum_percent == 100
    error_message = "The old task must stop before the new one starts (minimum healthy 0, maximum 100)."
  }

  assert {
    condition     = aws_ecs_service.foxtrail.health_check_grace_period_seconds == 900
    error_message = "Health check grace period must be 900 seconds for migrations."
  }

  assert {
    condition     = aws_ecs_service.foxtrail.deployment_circuit_breaker[0].enable && !aws_ecs_service.foxtrail.deployment_circuit_breaker[0].rollback
    error_message = "Circuit breaker on, without automatic rollback."
  }

  assert {
    condition = (
      aws_efs_access_point.data.posix_user[0].uid == 1000 &&
      aws_efs_access_point.data.posix_user[0].gid == 1000 &&
      aws_efs_access_point.data.root_directory[0].creation_info[0].owner_uid == 1000 &&
      aws_efs_access_point.data.root_directory[0].creation_info[0].permissions == "0750"
    )
    error_message = "The EFS access point must use uid and gid 1000."
  }

  assert {
    condition = (
      length(aws_ecs_task_definition.foxtrail.volume) == 1 &&
      one(aws_ecs_task_definition.foxtrail.volume).efs_volume_configuration[0].authorization_config[0].access_point_id == aws_efs_access_point.data.id &&
      one(aws_ecs_task_definition.foxtrail.volume).efs_volume_configuration[0].transit_encryption == "ENABLED" &&
      one(aws_ecs_task_definition.foxtrail.volume).efs_volume_configuration[0].authorization_config[0].iam == "ENABLED"
    )
    error_message = "One EFS volume through the access point, with TLS and IAM authorization."
  }

  assert {
    condition = (
      length(jsondecode(aws_ecs_task_definition.foxtrail.container_definitions)) == 2 &&
      alltrue([
        for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) :
        contains([for m in c.mountPoints : m.containerPath if m.sourceVolume == "data"], "/data") && c.user == "1000:1000"
      ])
    )
    error_message = "Both containers (foxtrail and zoekt) mount the data volume at /data as 1000:1000."
  }

  assert {
    condition = (
      one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "zoekt"]).command ==
      ["zoekt-webserver", "-index", "/data/index", "-listen", "127.0.0.1:6070", "-rpc", "-html=false"]
    )
    error_message = "zoekt must listen on 127.0.0.1:6070 only."
  }

  assert {
    condition     = length(aws_ecs_service.devlake.load_balancer) == 0 && length(aws_ecs_service.foxtrail.load_balancer) == 1
    error_message = "DevLake must not be attached to the load balancer."
  }

  assert {
    condition = (
      aws_lb_listener.https.port == 443 &&
      aws_lb_listener.https.protocol == "HTTPS" &&
      aws_lb_listener.https.certificate_arn == var.certificate_arn
    )
    error_message = "The HTTPS listener must be on 443 with the given certificate."
  }

  assert {
    condition = (
      aws_lb_listener.http.port == 80 &&
      aws_lb_listener.http.default_action[0].type == "redirect" &&
      aws_lb_listener.http.default_action[0].redirect[0].protocol == "HTTPS" &&
      aws_lb_listener.http.default_action[0].redirect[0].port == "443"
    )
    error_message = "HTTP must redirect to HTTPS."
  }

  assert {
    condition     = aws_lb.this.internal && aws_lb_target_group.foxtrail.health_check[0].path == "/healthz"
    error_message = "Internal load balancer by default, health check /healthz."
  }

  assert {
    condition     = length(aws_ecs_service.collector) == 0
    error_message = "No Collector unless collector_enabled."
  }
}

run "microsoft_sign_in" {
  command = plan

  variables {
    auth_mode      = "microsoft"
    oidc_issuer    = "https://login.microsoftonline.com/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee/v2.0"
    oidc_client_id = "ffffffff-1111-2222-3333-aaaabbbbcccc"
    secret_env_names = [
      "FOXTRAIL_DATABASE_URL",
      "FOXTRAIL_SESSION_SECRET",
      "FOXTRAIL_LICENSE_KEY",
      "FOXTRAIL_GITHUB_APP_PRIVATE_KEY",
      "FOXTRAIL_OIDC_CLIENT_SECRET",
      "FOXTRAIL_GITHUB_WEBHOOK_SECRET",
      "FOXTRAIL_MODEL_API_KEY",
    ]
  }

  assert {
    condition = toset([
      for e in one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "foxtrail"]).environment : e.name
      ]) == toset([
      for e in var.expected_env : e[0] if e[1] == "value" && contains(["all", "microsoft"], e[2])
    ])
    error_message = "Foxtrail's plain environment differs from scripts/expected/foxtrail-env.txt (Microsoft sign-in)."
  }

  assert {
    condition = toset([
      for s in one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "foxtrail"]).secrets : s.name
      ]) == toset([
      for e in var.expected_env : e[0] if contains(["secret", "optional-secret"], e[1]) && contains(["all", "microsoft"], e[2])
    ])
    error_message = "Foxtrail's secrets differ from scripts/expected/foxtrail-env.txt (Microsoft sign-in)."
  }
}

run "optional_settings_set" {
  command = plan

  variables {
    model_base_url         = "https://models.example.com"
    model_id               = "example-model"
    alternate_host         = "foxtrail.acme-cdn.example.com"
    delivery_collect_cron  = "0 */3 * * *"
    delivery_sync_minutes  = 30
    usage_retention_days   = 500
    products_enabled       = true
    ai_attribution_enabled = false
  }

  assert {
    condition = toset([
      for e in one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "foxtrail"]).environment : e.name
      ]) == toset([
      for e in var.expected_env : e[0] if e[1] == "value" && contains(["all", "password", "set"], e[2])
    ])
    error_message = "With every optional value set, the environment must hold every plain setting."
  }
}

run "collector_datadog" {
  command = plan

  variables {
    collector_enabled       = true
    collector_config        = "datadog"
    collector_secret_arn    = "arn:aws:secretsmanager:us-east-1:111122223333:secret:acme/foxtrail-collector-AbCdEf"
    collector_ingress_cidrs = ["10.20.0.0/16"]
    collector_environment   = { DD_SITE = "datadoghq.com" }
  }

  assert {
    condition     = one(jsondecode(aws_ecs_task_definition.collector[0].container_definitions)).command == ["--config=env:OTEL_CONFIG"]
    error_message = "The Collector reads its configuration from OTEL_CONFIG."
  }

  assert {
    condition = (
      one([for e in one(jsondecode(aws_ecs_task_definition.collector[0].container_definitions)).environment : e.value if e.name == "OTEL_CONFIG"]) ==
      file("../../collector/foxtrail-datadog.yaml")
    )
    error_message = "OTEL_CONFIG must be collector/foxtrail-datadog.yaml."
  }

  assert {
    condition     = toset([for s in one(jsondecode(aws_ecs_task_definition.collector[0].container_definitions)).secrets : s.name]) == toset(["FOXTRAIL_OTEL_TOKEN", "DD_API_KEY"])
    error_message = "The Datadog Collector reads FOXTRAIL_OTEL_TOKEN and DD_API_KEY."
  }

  assert {
    condition     = length(aws_ecs_service.collector[0].load_balancer) == 0 && length(aws_ecs_service.collector[0].service_registries) == 1
    error_message = "The Collector is found through Cloud Map, not the load balancer."
  }
}

run "rejects_http_public_url" {
  command = plan

  variables {
    public_url = "http://foxtrail.example.com"
  }

  expect_failures = [var.public_url]
}

run "rejects_latest_image" {
  command = plan

  variables {
    image_tag = "latest"
  }

  expect_failures = [var.image_tag]
}

run "rejects_missing_required_secret" {
  command = plan

  variables {
    secret_env_names = ["FOXTRAIL_DATABASE_URL", "FOXTRAIL_SESSION_SECRET", "FOXTRAIL_GITHUB_APP_PRIVATE_KEY"]
  }

  expect_failures = [var.secret_env_names]
}
