# Plan-only tests with a mocked AWS provider: no AWS account needed.
# Run from modules/aws-ecs:  terraform init -backend=false && terraform test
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
  mock_data "aws_ssm_parameter" {
    defaults = { value = "ami-0123456789abcdef0" }
  }
  mock_resource "aws_iam_instance_profile" {
    defaults = { arn = "arn:aws:iam::111122223333:instance-profile/acme-foxtrail-instance" }
  }
  mock_resource "aws_autoscaling_group" {
    defaults = { arn = "arn:aws:autoscaling:us-east-1:111122223333:autoScalingGroup:abc:autoScalingGroupName/acme-foxtrail-ecs" }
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

  # size small (the default) keeps 0.1.0's task sizes.
  assert {
    condition = (
      aws_ecs_task_definition.foxtrail.cpu == "2048" && aws_ecs_task_definition.foxtrail.memory == "8192" &&
      aws_ecs_task_definition.devlake.cpu == "512" && aws_ecs_task_definition.devlake.memory == "2048"
    )
    error_message = "size small: Foxtrail 2048/8192, DevLake 512/2048."
  }

  assert {
    condition     = length([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "database-init"]) == 0
    error_message = "No database-init container unless database_init."
  }

  assert {
    condition     = length(aws_autoscaling_group.ec2) == 0 && length(aws_ecs_service.foxtrail.capacity_provider_strategy) == 0
    error_message = "capacity fargate creates no instances and no capacity provider strategy."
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

run "size_medium" {
  command = plan

  variables {
    size = "medium"
  }

  assert {
    condition = (
      aws_ecs_task_definition.foxtrail.cpu == "4096" && aws_ecs_task_definition.foxtrail.memory == "16384" &&
      aws_ecs_task_definition.devlake.cpu == "1024" && aws_ecs_task_definition.devlake.memory == "4096"
    )
    error_message = "size medium: Foxtrail 4096/16384, DevLake 1024/4096."
  }
}

run "size_large_with_override" {
  command = plan

  variables {
    size            = "large"
    foxtrail_memory = 61440
  }

  assert {
    condition = (
      aws_ecs_task_definition.foxtrail.cpu == "8192" && aws_ecs_task_definition.foxtrail.memory == "61440" &&
      aws_ecs_task_definition.devlake.cpu == "2048" && aws_ecs_task_definition.devlake.memory == "8192"
    )
    error_message = "size large: Foxtrail 8192 CPU, DevLake 2048/8192; foxtrail_memory overrides the size."
  }
}

run "rejects_unknown_size" {
  command = plan

  variables {
    size = "huge"
  }

  expect_failures = [var.size]
}

run "capacity_ec2" {
  command = plan

  variables {
    capacity = "ec2"
    size     = "medium"
  }

  assert {
    condition = alltrue([
      for td in [aws_ecs_task_definition.foxtrail, aws_ecs_task_definition.devlake] :
      td.requires_compatibilities == toset(["EC2"]) && td.network_mode == "awsvpc"
    ])
    error_message = "With capacity ec2, the task definitions require EC2 and keep awsvpc."
  }

  assert {
    condition = alltrue([
      for svc in [aws_ecs_service.foxtrail, aws_ecs_service.devlake] :
      one(svc.capacity_provider_strategy).capacity_provider == "acme-foxtrail-ec2" &&
      one(svc.ordered_placement_strategy).type == "binpack"
    ])
    error_message = "With capacity ec2, the services use the capacity provider, not a launch type."
  }

  assert {
    condition = (
      aws_launch_template.ec2[0].instance_type == "m7i.2xlarge" &&
      aws_launch_template.ec2[0].image_id == "ami-0123456789abcdef0" &&
      data.aws_ssm_parameter.ecs_ami[0].name == "/aws/service/ecs/optimized-ami/amazon-linux-2023/recommended/image_id"
    )
    error_message = "size medium on EC2: m7i.2xlarge from the ECS-optimized Amazon Linux 2023 AMI."
  }

  assert {
    condition = (
      aws_launch_template.ec2[0].metadata_options[0].http_tokens == "required" &&
      strcontains(base64decode(aws_launch_template.ec2[0].user_data), "ECS_CLUSTER=acme-foxtrail") &&
      strcontains(base64decode(aws_launch_template.ec2[0].user_data), "ECS_AWSVPC_BLOCK_IMDS=true")
    )
    error_message = "The instances join the cluster, require IMDSv2 and keep the tasks away from the instance metadata."
  }

  assert {
    condition = (
      aws_autoscaling_group.ec2[0].protect_from_scale_in &&
      aws_autoscaling_group.ec2[0].vpc_zone_identifier == toset(var.private_subnet_ids) &&
      aws_ecs_capacity_provider.ec2[0].auto_scaling_group_provider[0].managed_scaling[0].status == "ENABLED" &&
      aws_ecs_capacity_provider.ec2[0].auto_scaling_group_provider[0].managed_termination_protection == "ENABLED"
    )
    error_message = "The Auto Scaling group runs in the private subnets under a capacity provider with managed scaling."
  }

  assert {
    condition     = one(aws_ecs_task_definition.foxtrail.volume).efs_volume_configuration[0].file_system_id == aws_efs_file_system.data.id
    error_message = "/data stays on EFS with capacity ec2."
  }
}

run "capacity_ec2_large_instance" {
  command = plan

  variables {
    capacity = "ec2"
    size     = "large"
  }

  assert {
    condition     = aws_launch_template.ec2[0].instance_type == "m7i.4xlarge"
    error_message = "size large on EC2: m7i.4xlarge."
  }
}

run "capacity_ec2_instance_override" {
  command = plan

  variables {
    capacity      = "ec2"
    instance_type = "m7i.8xlarge"
    ami_id        = "ami-0fedcba9876543210"
  }

  assert {
    condition     = aws_launch_template.ec2[0].instance_type == "m7i.8xlarge" && aws_launch_template.ec2[0].image_id == "ami-0fedcba9876543210" && length(data.aws_ssm_parameter.ecs_ami) == 0
    error_message = "instance_type and ami_id override the size and the SSM parameter."
  }
}

run "rejects_ec2_with_existing_cluster" {
  command = plan

  variables {
    capacity    = "ec2"
    cluster_arn = "arn:aws:ecs:us-east-1:111122223333:cluster/acme-shared"
  }

  expect_failures = [var.capacity]
}

run "provided_secret" {
  command = plan

  variables {
    provided_secret_arn = "arn:aws:secretsmanager:us-east-1:111122223333:secret:acme/foxtrail-provided-AbCdEf"
    secret_env_names = [
      "FOXTRAIL_DATABASE_URL",
      "FOXTRAIL_SESSION_SECRET",
      "FOXTRAIL_INITIAL_ADMIN_PASSWORD",
    ]
  }

  assert {
    condition = {
      for s in one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "foxtrail"]).secrets : s.name => s.valueFrom
      } == {
      FOXTRAIL_DATABASE_URL           = "${var.secret_arn}:FOXTRAIL_DATABASE_URL::"
      FOXTRAIL_SESSION_SECRET         = "${var.secret_arn}:FOXTRAIL_SESSION_SECRET::"
      FOXTRAIL_INITIAL_ADMIN_PASSWORD = "${var.secret_arn}:FOXTRAIL_INITIAL_ADMIN_PASSWORD::"
      FOXTRAIL_LICENSE_KEY            = "${var.provided_secret_arn}:FOXTRAIL_LICENSE_KEY::"
      FOXTRAIL_GITHUB_APP_PRIVATE_KEY = "${var.provided_secret_arn}:FOXTRAIL_GITHUB_APP_PRIVATE_KEY::"
    }
    error_message = "The license key and the GitHub App key come from provided_secret_arn, the rest from secret_arn."
  }

  assert {
    condition = (
      contains(jsondecode(aws_iam_role_policy.execution_secrets.policy).Statement[0].Resource, var.secret_arn) &&
      contains(jsondecode(aws_iam_role_policy.execution_secrets.policy).Statement[0].Resource, var.provided_secret_arn)
    )
    error_message = "The execution role reads both secrets."
  }
}

run "rejects_provided_secret_without_license_key" {
  command = plan

  variables {
    provided_secret_arn       = "arn:aws:secretsmanager:us-east-1:111122223333:secret:acme/foxtrail-provided-AbCdEf"
    provided_secret_env_names = ["FOXTRAIL_GITHUB_APP_PRIVATE_KEY"]
    secret_env_names          = ["FOXTRAIL_DATABASE_URL", "FOXTRAIL_SESSION_SECRET"]
  }

  expect_failures = [var.secret_env_names]
}

run "rejects_key_in_both_secrets" {
  command = plan

  variables {
    provided_secret_arn = "arn:aws:secretsmanager:us-east-1:111122223333:secret:acme/foxtrail-provided-AbCdEf"
  }

  expect_failures = [var.secret_env_names]
}

run "database_init" {
  command = plan

  variables {
    database_init = true
  }

  assert {
    condition = (
      one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "database-init"]).image == "postgres:16.16" &&
      !one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "database-init"]).essential
    )
    error_message = "database-init runs postgres:16.16 and is not essential."
  }

  assert {
    condition = (
      one([for e in one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "database-init"]).environment : e.value if e.name == "CREATE_SQL"]) ==
      file("../../charts/foxtrail/files/database/create.sql")
    )
    error_message = "CREATE_SQL must be charts/foxtrail/files/database/create.sql."
  }

  assert {
    condition = {
      for s in one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "database-init"]).secrets : s.name => s.valueFrom
      } == {
      DATABASE_ADMIN_URL   = "${var.secret_arn}:DATABASE_ADMIN_URL::"
      FOXTRAIL_DB_PASSWORD = "${var.secret_arn}:FOXTRAIL_DB_PASSWORD::"
      DEVLAKE_DB_PASSWORD  = "${var.secret_arn}:DEVLAKE_DB_PASSWORD::"
    }
    error_message = "database-init reads DATABASE_ADMIN_URL, FOXTRAIL_DB_PASSWORD and DEVLAKE_DB_PASSWORD from secret_arn."
  }

  assert {
    condition = strcontains(
      join(" ", one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "database-init"]).command),
      "psql \"$DATABASE_ADMIN_URL\" -v foxtrail_password=\"$FOXTRAIL_DB_PASSWORD\" -v devlake_password=\"$DEVLAKE_DB_PASSWORD\" -f -"
    )
    error_message = "database-init runs psql with the administrator's URL and the two role passwords."
  }

  assert {
    condition = contains(
      one([for c in jsondecode(aws_ecs_task_definition.foxtrail.container_definitions) : c if c.name == "foxtrail"]).dependsOn,
      { containerName = "database-init", condition = "SUCCESS" }
    )
    error_message = "Foxtrail starts only after database-init succeeds."
  }
}

run "rejects_database_init_with_admin_url_in_foxtrail" {
  command = plan

  variables {
    database_init    = true
    secret_env_names = ["FOXTRAIL_DATABASE_URL", "FOXTRAIL_SESSION_SECRET", "FOXTRAIL_LICENSE_KEY", "FOXTRAIL_GITHUB_APP_PRIVATE_KEY", "DATABASE_ADMIN_URL"]
  }

  expect_failures = [var.database_init]
}
