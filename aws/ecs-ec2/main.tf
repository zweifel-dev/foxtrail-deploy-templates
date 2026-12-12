# Foxtrail on Amazon ECS: the network (optional), RDS for PostgreSQL 16, the
# certificate, the secrets, and the modules/aws-ecs module for the rest (ECS
# services, load balancer, EFS for /data). See README.md.

provider "aws" {
  region = var.region

  default_tags {
    tags = { Application = "foxtrail" }
  }
}

locals {
  host = regex("^https://([^/]+)/?$", var.public_url)[0]

  # SIZES.md. The task sizes (and, on EC2, the instance type) are picked by
  # the module from the same size.
  sizes = {
    small  = { database_instance_class = "db.t4g.medium", database_storage_gb = 50, database_multi_az = false }
    medium = { database_instance_class = "db.m7g.large", database_storage_gb = 100, database_multi_az = true }
    large  = { database_instance_class = "db.m7g.xlarge", database_storage_gb = 200, database_multi_az = true }
  }
  size = local.sizes[var.size]

  database_instance_class = coalesce(var.database_instance_class, local.size.database_instance_class)
  database_storage_gb     = coalesce(var.database_storage_gb, local.size.database_storage_gb)
  database_multi_az       = var.database_multi_az != null ? var.database_multi_az : local.size.database_multi_az
}

module "foxtrail" {
  source = "../../modules/aws-ecs"

  name          = var.name
  tags          = var.tags
  size          = var.size
  capacity      = local.capacity
  instance_type = local.instance_type
  ami_id        = local.ami_id

  foxtrail_cpu    = var.foxtrail_cpu
  foxtrail_memory = var.foxtrail_memory
  devlake_cpu     = var.devlake_cpu
  devlake_memory  = var.devlake_memory

  vpc_id             = local.vpc_id
  private_subnet_ids = local.private_subnet_ids
  alb_subnet_ids     = local.alb_subnet_ids
  alb_internal       = var.alb_internal
  alb_ingress_cidrs  = var.allowed_cidrs
  certificate_arn    = local.certificate_arn

  public_url          = var.public_url
  image_tag           = var.image_tag
  github_app_id       = var.github_app_id
  initial_admin_email = var.initial_admin_email

  # Read through the secret version, so the services wait until the
  # generated values are stored.
  secret_arn          = aws_secretsmanager_secret_version.generated.secret_arn
  secret_env_names    = ["FOXTRAIL_DATABASE_URL", "FOXTRAIL_SESSION_SECRET", "FOXTRAIL_INITIAL_ADMIN_PASSWORD"]
  provided_secret_arn = aws_secretsmanager_secret.provided.arn
  devlake_secret_arn  = aws_secretsmanager_secret_version.generated.secret_arn

  database_init = true
}
