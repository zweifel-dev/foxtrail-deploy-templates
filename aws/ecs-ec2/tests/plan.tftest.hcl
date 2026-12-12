# Plan-only tests with mocked providers: no AWS account needed.
# Run from aws/ecs-ec2:  terraform init -backend=false && terraform test

mock_provider "aws" {
  override_during = plan

  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b", "us-east-1c"] }
  }
  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }
  mock_data "aws_vpc" {
    defaults = { cidr_block = "10.40.0.0/16" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_ssm_parameter" {
    defaults = { value = "ami-0123456789abcdef0" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111122223333:role/foxtrail-mock" }
  }
  mock_resource "aws_iam_instance_profile" {
    defaults = { arn = "arn:aws:iam::111122223333:instance-profile/foxtrail-instance" }
  }
  mock_resource "aws_autoscaling_group" {
    defaults = { arn = "arn:aws:autoscaling:us-east-1:111122223333:autoScalingGroup:abc:autoScalingGroupName/foxtrail-ecs" }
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
    defaults = { arn = "arn:aws:ecs:us-east-1:111122223333:cluster/foxtrail" }
  }
  mock_resource "aws_ecs_task_definition" {
    defaults = { arn = "arn:aws:ecs:us-east-1:111122223333:task-definition/foxtrail:1" }
  }
  mock_resource "aws_lb" {
    defaults = {
      arn      = "arn:aws:elasticloadbalancing:us-east-1:111122223333:loadbalancer/app/foxtrail/abc"
      dns_name = "foxtrail-0123456789.us-east-1.elb.amazonaws.com"
      zone_id  = "Z35SXDOTRQ7X7K"
    }
  }
  mock_resource "aws_lb_target_group" {
    defaults = { arn = "arn:aws:elasticloadbalancing:us-east-1:111122223333:targetgroup/foxtrail-app/abc" }
  }
  mock_resource "aws_service_discovery_service" {
    defaults = { arn = "arn:aws:servicediscovery:us-east-1:111122223333:service/srv-abc" }
  }
  mock_resource "aws_subnet" {
    defaults = { id = "subnet-0mock" }
  }
  mock_resource "aws_security_group" {
    defaults = { id = "sg-0mock" }
  }
  mock_resource "aws_secretsmanager_secret_version" {
    defaults = { secret_arn = "arn:aws:secretsmanager:us-east-1:111122223333:secret:foxtrail/generated-AbCdEf" }
  }
  mock_resource "aws_db_instance" {
    defaults = { address = "foxtrail.abcdefghijkl.us-east-1.rds.amazonaws.com" }
  }
  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:us-east-1:111122223333:certificate/1a2b3c4d-aaaa-bbbb-cccc-0a1b2c3d4e5f"
      domain_validation_options = [{
        domain_name           = "foxtrail.acme.example.com"
        resource_record_name  = "_abc.foxtrail.acme.example.com."
        resource_record_type  = "CNAME"
        resource_record_value = "_def.acm-validations.aws."
      }]
    }
  }
  mock_resource "aws_acm_certificate_validation" {
    defaults = { certificate_arn = "arn:aws:acm:us-east-1:111122223333:certificate/1a2b3c4d-aaaa-bbbb-cccc-0a1b2c3d4e5f" }
  }
}

mock_provider "random" {
  override_during = plan

  mock_resource "random_password" {
    defaults = { result = "Mock0Password0Value0For0Tests000" }
  }
}

override_resource {
  target          = aws_secretsmanager_secret.generated
  override_during = plan
  values = {
    id  = "arn:aws:secretsmanager:us-east-1:111122223333:secret:foxtrail/generated-AbCdEf"
    arn = "arn:aws:secretsmanager:us-east-1:111122223333:secret:foxtrail/generated-AbCdEf"
  }
}

override_resource {
  target          = aws_secretsmanager_secret.provided
  override_during = plan
  values = {
    id  = "arn:aws:secretsmanager:us-east-1:111122223333:secret:foxtrail/provided-AbCdEf"
    arn = "arn:aws:secretsmanager:us-east-1:111122223333:secret:foxtrail/provided-AbCdEf"
  }
}

variables {
  region              = "us-east-1"
  public_url          = "https://foxtrail.acme.example.com"
  github_app_id       = "123456"
  initial_admin_email = "platform-admin@acme.example.com"
}

run "small" {
  command = plan

  assert {
    condition = (
      aws_db_instance.this.instance_class == "db.t4g.medium" &&
      aws_db_instance.this.allocated_storage == 50 &&
      !aws_db_instance.this.multi_az
    )
    error_message = "size small: db.t4g.medium, 50 GiB, one zone."
  }

  assert {
    condition = (
      module.foxtrail.task_sizes.foxtrail.cpu == 2048 && module.foxtrail.task_sizes.foxtrail.memory == 8192 &&
      module.foxtrail.task_sizes.devlake.cpu == 512 && module.foxtrail.task_sizes.devlake.memory == 2048
    )
    error_message = "size small: Foxtrail 2 vCPU and 8 GiB, DevLake 0.5 vCPU and 2 GiB."
  }

  assert {
    condition     = module.foxtrail.instance_type == "m7i.xlarge" && output.sizes.instance_type == "m7i.xlarge"
    error_message = "size small on EC2: m7i.xlarge."
  }

  assert {
    condition = (
      aws_db_instance.this.engine == "postgres" && aws_db_instance.this.engine_version == "16" &&
      aws_db_instance.this.storage_type == "gp3" && aws_db_instance.this.storage_encrypted &&
      aws_db_instance.this.backup_retention_period == 7 && aws_db_instance.this.deletion_protection &&
      !aws_db_instance.this.publicly_accessible && !aws_db_instance.this.skip_final_snapshot
    )
    error_message = "RDS for PostgreSQL 16: gp3, encrypted, 7 days of backups, deletion protection, private, final snapshot."
  }

  assert {
    condition = (
      aws_db_parameter_group.this.family == "postgres16" &&
      one([for p in aws_db_parameter_group.this.parameter : p.value if p.name == "rds.force_ssl"]) == "1"
    )
    error_message = "The parameter group requires TLS (rds.force_ssl = 1)."
  }

  assert {
    condition = (
      length(aws_vpc.this) == 1 && length(aws_subnet.private) == 2 && length(aws_subnet.public) == 2 &&
      length(aws_nat_gateway.this) == 1 && aws_subnet.private[0].availability_zone != aws_subnet.private[1].availability_zone
    )
    error_message = "create_network: a VPC with two private and two public subnets in two zones, one NAT gateway."
  }

  assert {
    condition     = aws_db_subnet_group.this.subnet_ids == toset(aws_subnet.private[*].id)
    error_message = "The database is in the private subnets."
  }

  assert {
    condition = (
      toset(keys(aws_vpc_security_group_ingress_rule.database)) == toset(["foxtrail", "devlake"]) &&
      alltrue([for rule in aws_vpc_security_group_ingress_rule.database : rule.from_port == 5432 && rule.cidr_ipv4 == null])
    )
    error_message = "Only the Foxtrail and DevLake tasks reach the database, on 5432."
  }

  assert {
    condition = (
      aws_secretsmanager_secret_version.generated.secret_id == aws_secretsmanager_secret.generated.id &&
      aws_secretsmanager_secret_version.generated.secret_id != aws_secretsmanager_secret.provided.id
    )
    error_message = "The only secret version is the generated one: the provided secret stays an empty shell."
  }

  assert {
    condition = toset(keys(jsondecode(nonsensitive(aws_secretsmanager_secret_version.generated.secret_string)))) == toset([
      "FOXTRAIL_DATABASE_URL", "FOXTRAIL_SESSION_SECRET", "FOXTRAIL_INITIAL_ADMIN_PASSWORD",
      "DATABASE_ADMIN_URL", "FOXTRAIL_DB_PASSWORD", "DEVLAKE_DB_PASSWORD",
      "DB_URL", "ENCRYPTION_SECRET",
    ])
    error_message = "The generated secret holds what Foxtrail, database-init and DevLake read, and nothing you bring."
  }

  assert {
    condition = alltrue([
      for key in ["FOXTRAIL_DATABASE_URL", "DATABASE_ADMIN_URL", "DB_URL"] :
      strcontains(jsondecode(nonsensitive(aws_secretsmanager_secret_version.generated.secret_string))[key], "@foxtrail.abcdefghijkl.us-east-1.rds.amazonaws.com:5432/") &&
      strcontains(jsondecode(nonsensitive(aws_secretsmanager_secret_version.generated.secret_string))[key], "sslmode=require")
    ])
    error_message = "Every database URL points at the RDS instance with sslmode=require."
  }

  assert {
    condition = (
      startswith(jsondecode(nonsensitive(aws_secretsmanager_secret_version.generated.secret_string)).DB_URL, "postgres://foxtrail_devlake:") &&
      endswith(jsondecode(nonsensitive(aws_secretsmanager_secret_version.generated.secret_string)).DB_URL, "&search_path=devlake") &&
      startswith(jsondecode(nonsensitive(aws_secretsmanager_secret_version.generated.secret_string)).DATABASE_ADMIN_URL, "postgresql://foxtrail_admin:")
    )
    error_message = "DevLake connects as foxtrail_devlake with search_path=devlake; database-init as the master user."
  }

  assert {
    condition = (
      random_password.devlake_encryption.length == 128 && random_password.devlake_encryption.upper &&
      !random_password.devlake_encryption.lower && !random_password.devlake_encryption.numeric && !random_password.devlake_encryption.special &&
      alltrue([for p in [random_password.session_secret, random_password.initial_admin, random_password.foxtrail_db, random_password.devlake_db, random_password.database_admin] : p.length >= 32 && !p.special])
    )
    error_message = "ENCRYPTION_SECRET is 128 upper-case letters; the other generated values are 32 or more letters and digits."
  }

  assert {
    condition = (
      strcontains(output.put_secrets, "put-secret-value --region us-east-1") &&
      strcontains(output.put_secrets, "--secret-id ${aws_secretsmanager_secret.provided.arn}") &&
      strcontains(output.put_secrets, "--rawfile app github-app.pem") &&
      strcontains(output.put_secrets, "$(cat license.key)") &&
      strcontains(output.put_secrets, "--force-new-deployment")
    )
    error_message = "put_secrets puts license.key and github-app.pem into the provided secret, then redeploys."
  }

  assert {
    condition     = length(aws_acm_certificate.this) == 1 && aws_acm_certificate.this[0].domain_name == "foxtrail.acme.example.com" && aws_acm_certificate.this[0].validation_method == "DNS"
    error_message = "A DNS-validated certificate for the public host."
  }

  assert {
    condition     = output.certificate_validation[0].type == "CNAME" && length(aws_route53_record.certificate_validation) == 0 && length(aws_route53_record.host) == 0
    error_message = "Without route53_zone_id, the validation CNAME is an output and Terraform writes no record."
  }
}

run "medium" {
  command = plan

  variables {
    size = "medium"
  }

  assert {
    condition = (
      aws_db_instance.this.instance_class == "db.m7g.large" &&
      aws_db_instance.this.allocated_storage == 100 &&
      aws_db_instance.this.multi_az
    )
    error_message = "size medium: db.m7g.large, 100 GiB, standby in a second zone."
  }

  assert {
    condition     = module.foxtrail.task_sizes.foxtrail.cpu == 4096 && module.foxtrail.task_sizes.foxtrail.memory == 16384 && module.foxtrail.task_sizes.devlake.memory == 4096
    error_message = "size medium: Foxtrail 4 vCPU and 16 GiB, DevLake 1 vCPU and 4 GiB."
  }

  assert {
    condition     = module.foxtrail.instance_type == "m7i.2xlarge"
    error_message = "size medium on EC2: m7i.2xlarge."
  }
}

run "large" {
  command = plan

  variables {
    size = "large"
  }

  assert {
    condition = (
      aws_db_instance.this.instance_class == "db.m7g.xlarge" &&
      aws_db_instance.this.allocated_storage == 200 &&
      aws_db_instance.this.multi_az
    )
    error_message = "size large: db.m7g.xlarge, 200 GiB, standby in a second zone."
  }

  assert {
    condition     = module.foxtrail.task_sizes.foxtrail.cpu == 8192 && module.foxtrail.task_sizes.foxtrail.memory == 32768 && module.foxtrail.task_sizes.devlake.memory == 8192
    error_message = "size large: Foxtrail 8 vCPU and 32 GiB, DevLake 2 vCPU and 8 GiB."
  }

  assert {
    condition     = module.foxtrail.instance_type == "m7i.4xlarge"
    error_message = "size large on EC2: m7i.4xlarge."
  }
}

run "overrides" {
  command = plan

  variables {
    size                    = "small"
    database_instance_class = "db.m7g.large"
    database_storage_gb     = 80
    database_multi_az       = true
    foxtrail_memory         = 12288
    instance_type           = "m7i.2xlarge"
  }

  assert {
    condition     = module.foxtrail.instance_type == "m7i.2xlarge"
    error_message = "instance_type overrides the size's instance type."
  }

  assert {
    condition = (
      aws_db_instance.this.instance_class == "db.m7g.large" && aws_db_instance.this.allocated_storage == 80 &&
      aws_db_instance.this.multi_az && module.foxtrail.task_sizes.foxtrail.memory == 12288 && module.foxtrail.task_sizes.foxtrail.cpu == 2048
    )
    error_message = "Each override changes one number and leaves the rest to the size."
  }
}

run "existing_network_route53_and_certificate" {
  command = plan

  variables {
    create_network     = false
    vpc_id             = "vpc-0a1b2c3d4e5f60718"
    private_subnet_ids = ["subnet-0a1b2c3d4e5f60718", "subnet-0f1e2d3c4b5a60718"]
    public_subnet_ids  = ["subnet-0b1c2d3e4f5a60718", "subnet-0e1d2c3b4a5f60718"]
    route53_zone_id    = "Z0123456789ABCDEFGHIJ"
    certificate_arn    = "arn:aws:acm:us-east-1:111122223333:certificate/9f8e7d6c-aaaa-bbbb-cccc-0a1b2c3d4e5f"
  }

  assert {
    condition     = length(aws_vpc.this) == 0 && length(aws_nat_gateway.this) == 0 && aws_db_subnet_group.this.subnet_ids == toset(var.private_subnet_ids)
    error_message = "create_network = false: no VPC, the database in the given private subnets."
  }

  assert {
    condition     = length(aws_acm_certificate.this) == 0 && output.certificate_arn == var.certificate_arn && length(output.certificate_validation) == 0
    error_message = "With certificate_arn, no certificate is requested."
  }

  assert {
    condition     = aws_route53_record.host[0].name == "foxtrail.acme.example.com" && one(aws_route53_record.host[0].alias).name == "foxtrail-0123456789.us-east-1.elb.amazonaws.com"
    error_message = "With route53_zone_id, Terraform adds the host's alias record."
  }
}

run "route53_zone" {
  command = plan

  variables {
    route53_zone_id = "Z0123456789ABCDEFGHIJ"
  }

  assert {
    condition = (
      aws_route53_record.certificate_validation["foxtrail.acme.example.com"].name == "_abc.foxtrail.acme.example.com." &&
      aws_route53_record.certificate_validation["foxtrail.acme.example.com"].type == "CNAME" &&
      length(aws_route53_record.host) == 1 && output.dns_record.created
    )
    error_message = "With route53_zone_id, Terraform adds the validation record and the host's record."
  }
}

run "rejects_unknown_size" {
  command = plan

  variables {
    size = "huge"
  }

  expect_failures = [var.size]
}

run "rejects_existing_network_without_ids" {
  command = plan

  variables {
    create_network = false
  }

  expect_failures = [var.vpc_id, var.private_subnet_ids, var.public_subnet_ids]
}
