# Cloud Map: DevLake and the Collector are found inside the VPC as
# devlake.<namespace> and collector.<namespace>. Neither is behind the load
# balancer.

resource "aws_service_discovery_private_dns_namespace" "this" {
  name        = local.namespace
  description = "Foxtrail services"
  vpc         = var.vpc_id
  tags        = var.tags
}

resource "aws_service_discovery_service" "devlake" {
  name = "devlake"

  dns_config {
    namespace_id   = aws_service_discovery_private_dns_namespace.this.id
    routing_policy = "MULTIVALUE"
    dns_records {
      type = "A"
      ttl  = 10
    }
  }

  tags = var.tags
}

resource "aws_service_discovery_service" "collector" {
  count = var.collector_enabled ? 1 : 0

  name = "collector"

  dns_config {
    namespace_id   = aws_service_discovery_private_dns_namespace.this.id
    routing_policy = "MULTIVALUE"
    dns_records {
      type = "A"
      ttl  = 10
    }
  }

  tags = var.tags
}
