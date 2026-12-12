# Plan-only tests with a mocked AWS provider: no AWS account needed.
# Run from aws/ec2-vm:  terraform init -backend=false && terraform test

mock_provider "aws" {
  override_during = plan

  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_ssm_parameter" {
    defaults = { insecure_value = "ami-0a1b2c3d4e5f60718" }
  }
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b", "us-east-1c"] }
  }
  mock_data "aws_subnet" {
    defaults = { vpc_id = "vpc-0f0e0d0c", availability_zone = "us-east-1b" }
  }
  mock_resource "aws_subnet" {
    defaults = { availability_zone = "us-east-1a" }
  }
  mock_resource "aws_ebs_volume" {
    defaults = { id = "vol-0a1b2c3d4e5f60718" }
  }
  mock_resource "aws_eip" {
    defaults = { public_ip = "198.51.100.7" }
  }
  mock_resource "aws_instance" {
    defaults = { id = "i-0a1b2c3d4e5f60718" }
  }
  mock_resource "aws_db_instance" {
    defaults = { address = "acme-foxtrail.abc.us-east-1.rds.amazonaws.com" }
  }
}

override_resource {
  target          = aws_secretsmanager_secret.license_key
  override_during = plan
  values          = { arn = "arn:aws:secretsmanager:us-east-1:111122223333:secret:acme-foxtrail/license-key-AbCdEf" }
}

override_resource {
  target          = aws_secretsmanager_secret.github_app_key
  override_during = plan
  values          = { arn = "arn:aws:secretsmanager:us-east-1:111122223333:secret:acme-foxtrail/github-app-private-key-AbCdEf" }
}

override_resource {
  target          = aws_secretsmanager_secret.database_admin
  override_during = plan
  values = {
    id  = "arn:aws:secretsmanager:us-east-1:111122223333:secret:acme-foxtrail/database-admin-password-AbCdEf"
    arn = "arn:aws:secretsmanager:us-east-1:111122223333:secret:acme-foxtrail/database-admin-password-AbCdEf"
  }
}

override_resource {
  target          = aws_security_group.vm
  override_during = plan
  values          = { id = "sg-0f1a2b3c" }
}

variables {
  region              = "us-east-1"
  name                = "acme-foxtrail"
  public_url          = "https://foxtrail.acme.example.com"
  github_app_id       = "123456"
  initial_admin_email = "platform-admin@acme.example.com"
}

run "small" {
  command = plan

  assert {
    condition     = aws_instance.vm.instance_type == "m7i.xlarge"
    error_message = "small: m7i.xlarge"
  }
  assert {
    condition     = aws_ebs_volume.data.size == 150 && aws_ebs_volume.data.type == "gp3" && aws_ebs_volume.data.encrypted
    error_message = "small: 150 GB gp3 encrypted data disk"
  }
  assert {
    condition     = aws_ebs_volume.data.availability_zone == "us-east-1a" && aws_subnet.public[0].availability_zone == "us-east-1a"
    error_message = "the data disk is in the VM's zone"
  }
  assert {
    condition     = aws_instance.vm.ami == "ami-0a1b2c3d4e5f60718"
    error_message = "the AMI comes from Canonical's SSM parameter"
  }
  assert {
    condition     = data.aws_ssm_parameter.ubuntu.name == "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
    error_message = "Ubuntu 24.04 amd64 gp3"
  }
  assert {
    condition     = aws_instance.vm.metadata_options[0].http_tokens == "required"
    error_message = "IMDSv2 only"
  }
  assert {
    condition     = aws_instance.vm.root_block_device[0].volume_size == 30 && aws_instance.vm.root_block_device[0].volume_type == "gp3" && aws_instance.vm.root_block_device[0].encrypted
    error_message = "30 GB gp3 encrypted root disk"
  }
  assert {
    condition     = aws_instance.vm.disable_api_termination
    error_message = "termination protection on by default"
  }
  assert {
    condition     = length(aws_db_instance.this) == 0 && length(aws_secretsmanager_secret.database_admin) == 0 && length(aws_subnet.database) == 0
    error_message = "small: the database runs on the VM by default"
  }
  assert {
    condition     = toset([for r in aws_vpc_security_group_ingress_rule.vm : r.from_port]) == toset([80, 443]) && alltrue([for r in aws_vpc_security_group_ingress_rule.vm : r.from_port == r.to_port && r.cidr_ipv4 == "0.0.0.0/0"])
    error_message = "only 80 and 443 in, from allowed_cidrs: no SSH"
  }
  assert {
    condition     = aws_iam_role_policy_attachment.ssm.policy_arn == "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
    error_message = "Session Manager instead of SSH"
  }
  assert {
    condition = (
      jsondecode(aws_iam_role_policy.secrets.policy).Statement[0].Action == "secretsmanager:GetSecretValue"
      && toset(jsondecode(aws_iam_role_policy.secrets.policy).Statement[0].Resource) == toset([aws_secretsmanager_secret.license_key.arn, aws_secretsmanager_secret.github_app_key.arn])
    )
    error_message = "the VM reads only the two secrets"
  }
  assert {
    condition = (
      aws_dlm_lifecycle_policy.data.policy_details[0].schedule[0].retain_rule[0].count == 7
      && aws_dlm_lifecycle_policy.data.policy_details[0].schedule[0].create_rule[0].interval == 24
      && aws_dlm_lifecycle_policy.data.policy_details[0].target_tags["FoxtrailSnapshot"] == "acme-foxtrail"
      && aws_ebs_volume.data.tags["FoxtrailSnapshot"] == "acme-foxtrail"
      && aws_instance.vm.root_block_device[0].tags["FoxtrailSnapshot"] == "acme-foxtrail"
    )
    error_message = "daily snapshots of the tagged data and system disks, seven kept"
  }
  assert {
    condition = alltrue([
      strcontains(aws_instance.vm.user_data, "TEMPLATES_REF='v0.2.0'"),
      strcontains(aws_instance.vm.user_data, "FOXTRAIL_HOST='foxtrail.acme.example.com'"),
      strcontains(aws_instance.vm.user_data, "DATA_VOLUME_ID='vol-0a1b2c3d4e5f60718'"),
      strcontains(aws_instance.vm.user_data, "DATABASE_HOST=''"),
      strcontains(aws_instance.vm.user_data, "RequiresMountsFor=/var/lib/docker"),
      strcontains(aws_instance.vm.user_data, "foxtrail-bootstrap.service"),
      startswith(aws_instance.vm.user_data, "#cloud-config\n"),
    ])
    error_message = "cloud-init writes the bootstrap settings, script and units"
  }
  assert {
    condition     = strcontains(output.put_secrets, "--secret-string file://license.key") && strcontains(output.put_secrets, "--secret-string file://github-app.pem")
    error_message = "put_secrets prints both commands"
  }
  assert {
    condition     = output.dns_record == "foxtrail.acme.example.com. A 198.51.100.7"
    error_message = "the DNS record points at the Elastic IP"
  }
  assert {
    condition     = aws_vpc.this[0].cidr_block == "10.42.0.0/16" && aws_subnet.public[0].cidr_block == "10.42.0.0/24"
    error_message = "create_network makes a small VPC"
  }
}

run "medium" {
  command = plan

  variables {
    size = "medium"
  }

  assert {
    condition     = aws_instance.vm.instance_type == "m7i.2xlarge" && aws_ebs_volume.data.size == 350
    error_message = "medium: m7i.2xlarge, 350 GB data disk"
  }
  assert {
    condition     = aws_db_instance.this[0].instance_class == "db.m7g.large" && aws_db_instance.this[0].allocated_storage == 100 && aws_db_instance.this[0].multi_az
    error_message = "medium: RDS db.m7g.large, 100 GB, Multi-AZ, by default"
  }
  assert {
    condition = alltrue([
      aws_db_instance.this[0].engine == "postgres",
      aws_db_instance.this[0].engine_version == "16",
      aws_db_instance.this[0].storage_type == "gp3",
      aws_db_instance.this[0].storage_encrypted,
      aws_db_instance.this[0].deletion_protection,
      aws_db_instance.this[0].backup_retention_period == 7,
      !aws_db_instance.this[0].publicly_accessible,
    ])
    error_message = "PostgreSQL 16, gp3, encrypted, deletion protection, 7 days of backups, private"
  }
  assert {
    condition     = contains([for p in aws_db_parameter_group.this[0].parameter : "${p.name}=${p.value}"], "rds.force_ssl=1")
    error_message = "the parameter group forces TLS"
  }
  assert {
    condition     = length(aws_subnet.database) == 2 && aws_subnet.database[0].availability_zone == "us-east-1a" && aws_subnet.database[1].availability_zone == "us-east-1b"
    error_message = "two private subnets in two zones for RDS"
  }
  assert {
    condition     = aws_vpc_security_group_ingress_rule.database[0].from_port == 5432 && aws_vpc_security_group_ingress_rule.database[0].referenced_security_group_id == aws_security_group.vm.id
    error_message = "5432 only from the VM"
  }
  assert {
    condition     = aws_secretsmanager_secret_version.database_admin[0].secret_id == aws_secretsmanager_secret.database_admin[0].id
    error_message = "only the generated database password has a secret version"
  }
  assert {
    condition     = length(jsondecode(aws_iam_role_policy.secrets.policy).Statement[0].Resource) == 3 && contains(jsondecode(aws_iam_role_policy.secrets.policy).Statement[0].Resource, aws_secretsmanager_secret.database_admin[0].arn)
    error_message = "the VM also reads the database password"
  }
  assert {
    condition = alltrue([
      strcontains(aws_instance.vm.user_data, "DATABASE_HOST='acme-foxtrail.abc.us-east-1.rds.amazonaws.com'"),
      strcontains(aws_instance.vm.user_data, "DATABASE_ADMIN_USER='foxtrail_admin'"),
    ])
    error_message = "the VM gets the database host and administrator"
  }
}

run "small_managed" {
  command = plan

  variables {
    database = "managed"
  }

  assert {
    condition     = aws_db_instance.this[0].instance_class == "db.t4g.medium" && aws_db_instance.this[0].allocated_storage == 50 && !aws_db_instance.this[0].multi_az
    error_message = "small managed: db.t4g.medium, 50 GB, one zone"
  }
}

run "medium_on_vm" {
  command = plan

  variables {
    size     = "medium"
    database = "on_vm"
  }

  assert {
    condition     = length(aws_db_instance.this) == 0
    error_message = "database = on_vm overrides medium's default"
  }
}

run "overrides" {
  command = plan

  variables {
    instance_type  = "m7i.4xlarge"
    data_volume_gb = 500
    allowed_cidrs  = ["203.0.113.0/24"]
    tls            = "internal"
  }

  assert {
    condition     = aws_instance.vm.instance_type == "m7i.4xlarge" && aws_ebs_volume.data.size == 500
    error_message = "instance type and data disk can be overridden"
  }
  assert {
    condition     = alltrue([for r in aws_vpc_security_group_ingress_rule.vm : r.cidr_ipv4 == "203.0.113.0/24"]) && length(aws_vpc_security_group_ingress_rule.vm) == 2
    error_message = "80 and 443 only from allowed_cidrs"
  }
  assert {
    condition     = strcontains(aws_instance.vm.user_data, "FOXTRAIL_TLS='internal'")
    error_message = "tls reaches install.sh"
  }
}

run "existing_network" {
  command = plan

  variables {
    size                = "medium"
    create_network      = false
    vpc_id              = "vpc-0f0e0d0c"
    subnet_id           = "subnet-0a1"
    database_subnet_ids = ["subnet-0b2", "subnet-0c3"]
  }

  assert {
    condition     = length(aws_vpc.this) == 0 && aws_instance.vm.subnet_id == "subnet-0a1" && aws_ebs_volume.data.availability_zone == "us-east-1b"
    error_message = "an existing subnet places the VM and its data disk"
  }
  assert {
    condition     = aws_db_subnet_group.this[0].subnet_ids == toset(["subnet-0b2", "subnet-0c3"])
    error_message = "RDS uses the given subnets"
  }
}

run "existing_network_needs_ids" {
  command = plan

  variables {
    create_network = false
  }

  expect_failures = [var.create_network]
}

run "rejects_large" {
  command = plan

  variables {
    size = "large"
  }

  expect_failures = [var.size]
}

run "rejects_unknown_database" {
  command = plan

  variables {
    database = "external"
  }

  expect_failures = [var.database]
}
