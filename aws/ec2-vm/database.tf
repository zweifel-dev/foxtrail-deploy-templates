# database = managed: RDS for PostgreSQL 16, private, encrypted, TLS only,
# seven days of backups, deletion protection, reachable only from the VM.
# The VM creates Foxtrail's database and roles there (install.sh
# --database-host).

resource "aws_db_subnet_group" "this" {
  count = local.managed_db ? 1 : 0

  name        = var.name
  description = "Foxtrail's database"
  subnet_ids  = local.database_subnet_ids

  lifecycle {
    precondition {
      condition     = length(local.database_subnet_ids) >= 2
      error_message = "database = managed needs database_subnet_ids in at least two Availability Zones (or create_network = true)."
    }
  }
}

resource "aws_security_group" "database" {
  count = local.managed_db ? 1 : 0

  name        = "${var.name}-database"
  description = "Foxtrail's database: PostgreSQL from the VM"
  vpc_id      = local.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "database" {
  count = local.managed_db ? 1 : 0

  security_group_id            = aws_security_group.database[0].id
  description                  = "PostgreSQL from the Foxtrail VM"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = aws_security_group.vm.id
}

resource "aws_db_parameter_group" "this" {
  count = local.managed_db ? 1 : 0

  name        = "${var.name}-postgres16"
  family      = "postgres16"
  description = "Foxtrail: TLS required"

  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }
}

resource "aws_db_instance" "this" {
  count = local.managed_db ? 1 : 0

  identifier     = var.name
  engine         = "postgres"
  engine_version = var.database_engine_version
  instance_class = local.database.instance_class
  multi_az       = local.database.multi_az

  allocated_storage = local.database.storage_gb
  storage_type      = "gp3"
  storage_encrypted = true

  username = var.database_admin_user
  password = random_password.database_admin[0].result

  db_subnet_group_name   = aws_db_subnet_group.this[0].name
  vpc_security_group_ids = [aws_security_group.database[0].id]
  publicly_accessible    = false
  parameter_group_name   = aws_db_parameter_group.this[0].name

  backup_retention_period     = var.database_backup_retention_days
  copy_tags_to_snapshot       = true
  deletion_protection         = var.deletion_protection
  skip_final_snapshot         = false
  final_snapshot_identifier   = "${var.name}-final"
  auto_minor_version_upgrade  = true
  allow_major_version_upgrade = false
  apply_immediately           = var.database_apply_immediately
}
