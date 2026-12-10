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

  secret_arns = compact([
    var.secret_arn,
    var.devlake_secret_arn,
    var.collector_enabled ? var.collector_secret_arn : null,
    var.repository_credentials_arn,
  ])
}
