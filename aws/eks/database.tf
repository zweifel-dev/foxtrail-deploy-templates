# RDS for PostgreSQL 16: private, encrypted, TLS only, seven days of
# backups, deletion protection. Foxtrail's database and its two roles are
# made later by the chart (databaseInit) with the administrator below.

resource "random_password" "database_admin" {
  length  = 32
  special = false
}

resource "aws_db_subnet_group" "this" {
  name        = var.name
  description = "Foxtrail's database"
  subnet_ids  = local.subnet_ids
}

resource "aws_security_group" "database" {
  name        = "${var.name}-database"
  description = "Foxtrail's database: PostgreSQL from the cluster"
  vpc_id      = local.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "database" {
  count = length(local.client_security_group_ids)

  security_group_id            = aws_security_group.database.id
  description                  = "PostgreSQL from the cluster"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = local.client_security_group_ids[count.index]
}

resource "aws_db_parameter_group" "this" {
  name        = "${var.name}-postgres16"
  family      = "postgres16"
  description = "Foxtrail: TLS required"

  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }
}

resource "aws_db_instance" "this" {
  identifier     = var.name
  engine         = "postgres"
  engine_version = var.database_engine_version
  instance_class = local.database.instance_class
  multi_az       = local.database.multi_az

  allocated_storage = local.database.storage_gb
  storage_type      = "gp3"
  storage_encrypted = true

  username = var.database_admin_user
  password = random_password.database_admin.result

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.database.id]
  publicly_accessible    = false
  parameter_group_name   = aws_db_parameter_group.this.name

  backup_retention_period     = var.database_backup_retention_days
  copy_tags_to_snapshot       = true
  deletion_protection         = var.deletion_protection
  skip_final_snapshot         = false
  final_snapshot_identifier   = "${var.name}-final"
  auto_minor_version_upgrade  = true
  allow_major_version_upgrade = false
  apply_immediately           = var.database_apply_immediately
}
