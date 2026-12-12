# RDS for PostgreSQL 16: private, encrypted, TLS required (rds.force_ssl),
# seven days of automated backups, deletion protection. Only the Foxtrail and
# DevLake tasks may connect.
# database-init, in the Foxtrail task, creates the foxtrail database, its two
# roles and DevLake's schema at each start (database/create.sql).

resource "aws_security_group" "database" {
  name        = "${var.name}-database"
  description = "Foxtrail PostgreSQL: 5432 from the Foxtrail and DevLake tasks only"
  vpc_id      = local.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-database" })
}

resource "aws_vpc_security_group_ingress_rule" "database" {
  for_each = toset(["foxtrail", "devlake"])

  security_group_id            = aws_security_group.database.id
  description                  = "PostgreSQL from ${var.name} ${each.key}"
  referenced_security_group_id = module.foxtrail.security_group_ids[each.key]
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_db_subnet_group" "this" {
  name       = var.name
  subnet_ids = local.private_subnet_ids
  tags       = var.tags
}

resource "aws_db_parameter_group" "this" {
  name   = "${var.name}-postgres16"
  family = "postgres16"
  tags   = var.tags

  parameter {
    name         = "rds.force_ssl"
    value        = "1"
    apply_method = "pending-reboot"
  }
}

resource "random_password" "database_admin" {
  length  = 32
  special = false
}

resource "aws_db_instance" "this" {
  identifier     = var.name
  engine         = "postgres"
  engine_version = "16"
  instance_class = local.database_instance_class

  allocated_storage     = local.database_storage_gb
  max_allocated_storage = local.database_storage_gb * 2
  storage_type          = "gp3"
  storage_encrypted     = true
  multi_az              = local.database_multi_az

  username = var.database_admin_user
  password = random_password.database_admin.result

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.database.id]
  parameter_group_name   = aws_db_parameter_group.this.name
  publicly_accessible    = false

  backup_retention_period    = 7
  copy_tags_to_snapshot      = true
  auto_minor_version_upgrade = true
  deletion_protection        = var.deletion_protection
  skip_final_snapshot        = false
  final_snapshot_identifier  = "${var.name}-final"

  # A size change applies at once (a few minutes' restart, or a failover
  # with a standby), not in the next maintenance window.
  apply_immediately = true

  tags = var.tags
}
