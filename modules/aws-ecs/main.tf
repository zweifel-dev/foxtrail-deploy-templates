data "aws_region" "current" {}

data "aws_vpc" "this" {
  id = var.vpc_id
}

locals {
  cluster_arn = var.cluster_arn != null ? var.cluster_arn : aws_ecs_cluster.this[0].arn
  namespace   = var.service_discovery_namespace != null ? var.service_discovery_namespace : "${var.name}.internal"
  public_url  = trimsuffix(var.public_url, "/")
  image       = "${var.image_repository}:${var.image_tag}"
  region      = data.aws_region.current.region

  alb_ingress_cidrs = var.alb_ingress_cidrs != null ? var.alb_ingress_cidrs : [data.aws_vpc.this.cidr_block]

  # SIZES.md. Fargate accepts these CPU and memory pairs; the instance types
  # hold both tasks together with room for the ECS agent and the system.
  sizes = {
    small  = { foxtrail_cpu = 2048, foxtrail_memory = 8192, devlake_cpu = 512, devlake_memory = 2048, instance_type = "m7i.xlarge" }
    medium = { foxtrail_cpu = 4096, foxtrail_memory = 16384, devlake_cpu = 1024, devlake_memory = 4096, instance_type = "m7i.2xlarge" }
    large  = { foxtrail_cpu = 8192, foxtrail_memory = 32768, devlake_cpu = 2048, devlake_memory = 8192, instance_type = "m7i.4xlarge" }
  }
  size = local.sizes[var.size]

  foxtrail_cpu    = coalesce(var.foxtrail_cpu, local.size.foxtrail_cpu)
  foxtrail_memory = coalesce(var.foxtrail_memory, local.size.foxtrail_memory)
  devlake_cpu     = coalesce(var.devlake_cpu, local.size.devlake_cpu)
  devlake_memory  = coalesce(var.devlake_memory, local.size.devlake_memory)
  instance_type   = coalesce(var.instance_type, local.size.instance_type)

  # Fargate, or the EC2 capacity provider (ec2.tf). A service names a launch
  # type or a capacity provider strategy, never both.
  fargate                  = var.capacity == "fargate"
  requires_compatibilities = local.fargate ? ["FARGATE"] : ["EC2"]
  launch_type              = local.fargate ? "FARGATE" : null
  platform_version         = local.fargate ? "LATEST" : null
  capacity_provider        = local.fargate ? [] : [aws_ecs_capacity_provider.ec2[0].name]

  secret_arns = compact([
    var.secret_arn,
    var.provided_secret_arn,
    var.devlake_secret_arn,
    var.collector_enabled ? var.collector_secret_arn : null,
    var.repository_credentials_arn,
  ])
}
