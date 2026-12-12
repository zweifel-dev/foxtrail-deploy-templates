# Plan-only tests with a mocked AWS provider: no AWS account needed.
# Run from aws/eks:  terraform init -backend=false && terraform test

mock_provider "aws" {
  override_during = plan

  mock_data "aws_eks_cluster" {
    defaults = {
      vpc_config = [{
        vpc_id                    = "vpc-0a1b2c3d"
        subnet_ids                = ["subnet-0b2", "subnet-0a1"]
        cluster_security_group_id = "sg-0c1a2b3c"
      }]
    }
  }
  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:us-east-1:111122223333:certificate/1a2b3c4d-aaaa-bbbb-cccc-0a1b2c3d4e5f"
      domain_validation_options = [{
        domain_name           = "foxtrail.acme.example.com"
        resource_record_name  = "_0a1b.foxtrail.acme.example.com."
        resource_record_type  = "CNAME"
        resource_record_value = "_0c1d.acm-validations.aws."
      }]
    }
  }
  mock_resource "aws_acm_certificate_validation" {
    defaults = {
      certificate_arn = "arn:aws:acm:us-east-1:111122223333:certificate/1a2b3c4d-aaaa-bbbb-cccc-0a1b2c3d4e5f"
    }
  }
  mock_resource "aws_db_instance" {
    defaults = { address = "acme-foxtrail.abc.us-east-1.rds.amazonaws.com" }
  }
}

variables {
  region       = "us-east-1"
  name         = "acme-foxtrail"
  cluster_name = "acme-prod"
  public_url   = "https://foxtrail.acme.example.com"
}

run "small" {
  command = plan

  assert {
    condition     = aws_db_instance.this.instance_class == "db.t4g.medium" && aws_db_instance.this.allocated_storage == 50 && !aws_db_instance.this.multi_az
    error_message = "small: db.t4g.medium, 50 GB, one zone"
  }
  assert {
    condition     = aws_db_instance.this.engine == "postgres" && aws_db_instance.this.engine_version == "16"
    error_message = "PostgreSQL 16"
  }
  assert {
    condition = alltrue([
      aws_db_instance.this.storage_type == "gp3",
      aws_db_instance.this.storage_encrypted,
      aws_db_instance.this.deletion_protection,
      aws_db_instance.this.backup_retention_period == 7,
      !aws_db_instance.this.publicly_accessible,
      !aws_db_instance.this.skip_final_snapshot,
    ])
    error_message = "gp3, encrypted, deletion protection, 7 days of backups, private, final snapshot"
  }
  assert {
    condition     = contains([for p in aws_db_parameter_group.this.parameter : "${p.name}=${p.value}"], "rds.force_ssl=1")
    error_message = "the parameter group forces TLS"
  }
  assert {
    condition     = aws_db_parameter_group.this.family == "postgres16"
    error_message = "parameter group family postgres16"
  }
  assert {
    condition     = aws_db_subnet_group.this.subnet_ids == toset(["subnet-0a1", "subnet-0b2"]) && aws_security_group.database.vpc_id == "vpc-0a1b2c3d"
    error_message = "the network comes from the cluster"
  }
  assert {
    condition = (
      length(aws_vpc_security_group_ingress_rule.database) == 1
      && aws_vpc_security_group_ingress_rule.database[0].referenced_security_group_id == "sg-0c1a2b3c"
      && aws_vpc_security_group_ingress_rule.database[0].from_port == 5432
      && aws_vpc_security_group_ingress_rule.database[0].to_port == 5432
    )
    error_message = "5432 only from the cluster security group"
  }
  assert {
    condition     = length(aws_acm_certificate.this) == 1 && aws_acm_certificate.this[0].domain_name == "foxtrail.acme.example.com" && aws_acm_certificate.this[0].validation_method == "DNS"
    error_message = "a DNS-validated certificate for the public host"
  }
  assert {
    condition     = output.certificate_validation_record.name == "_0a1b.foxtrail.acme.example.com." && length(aws_route53_record.certificate_validation) == 0
    error_message = "without a Route 53 zone, the validation record is an output"
  }
  assert {
    condition     = strcontains(output.next_steps, "--database-host acme-foxtrail.abc.us-east-1.rds.amazonaws.com --database-admin-user foxtrail_admin")
    error_message = "next_steps holds the setup.sh command"
  }
  assert {
    condition     = strcontains(output.next_steps, "helm install foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml")
    error_message = "next_steps holds the helm command"
  }
  assert {
    condition     = output.database_admin_user == "foxtrail_admin"
    error_message = "the administrator's name is an output"
  }
}

run "medium" {
  command = plan

  variables {
    size = "medium"
  }

  assert {
    condition     = aws_db_instance.this.instance_class == "db.m7g.large" && aws_db_instance.this.allocated_storage == 100 && aws_db_instance.this.multi_az
    error_message = "medium: db.m7g.large, 100 GB, Multi-AZ"
  }
}

run "large" {
  command = plan

  variables {
    size = "large"
  }

  assert {
    condition     = aws_db_instance.this.instance_class == "db.m7g.xlarge" && aws_db_instance.this.allocated_storage == 200 && aws_db_instance.this.multi_az
    error_message = "large: db.m7g.xlarge, 200 GB, Multi-AZ"
  }
}

run "overrides" {
  command = plan

  variables {
    size                    = "medium"
    database_instance_class = "db.m7g.xlarge"
    database_storage_gb     = 400
    database_multi_az       = false
  }

  assert {
    condition     = aws_db_instance.this.instance_class == "db.m7g.xlarge" && aws_db_instance.this.allocated_storage == 400 && !aws_db_instance.this.multi_az
    error_message = "each database number can be overridden"
  }
}

run "own_network_and_certificate" {
  command = plan

  variables {
    cluster_name                       = null
    vpc_id                             = "vpc-0f0e0d0c"
    database_subnet_ids                = ["subnet-0c3", "subnet-0d4"]
    database_client_security_group_ids = ["sg-0d0e0f01"]
    certificate_arn                    = "arn:aws:acm:us-east-1:111122223333:certificate/0f0e0d0c-aaaa-bbbb-cccc-0a1b2c3d4e5f"
  }

  assert {
    condition     = aws_security_group.database.vpc_id == "vpc-0f0e0d0c" && aws_vpc_security_group_ingress_rule.database[0].referenced_security_group_id == "sg-0d0e0f01"
    error_message = "the network comes from the variables"
  }
  assert {
    condition     = length(aws_acm_certificate.this) == 0 && output.certificate_arn == "arn:aws:acm:us-east-1:111122223333:certificate/0f0e0d0c-aaaa-bbbb-cccc-0a1b2c3d4e5f" && output.certificate_validation_record == null
    error_message = "a given certificate is used as is"
  }
}

run "route53_validation" {
  command = plan

  variables {
    route53_zone_id = "Z0123456789ABCDEFGHIJ"
  }

  assert {
    condition     = aws_route53_record.certificate_validation[0].name == "_0a1b.foxtrail.acme.example.com." && length(aws_acm_certificate_validation.this) == 1
    error_message = "with a zone, Terraform writes the validation record and waits"
  }
}

run "needs_a_network" {
  command = plan

  variables {
    cluster_name = null
  }

  expect_failures = [var.cluster_name]
}

run "rejects_unknown_size" {
  command = plan

  variables {
    size = "xlarge"
  }

  expect_failures = [var.size]
}
