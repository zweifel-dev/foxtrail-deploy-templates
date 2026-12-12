# One security group per part. Rules:
#   load balancer: 80 and 443 from alb_ingress_cidrs
#   Foxtrail:      8000 from the load balancer only
#   DevLake:       8080 from Foxtrail only
#   EFS:           2049 from Foxtrail only
#   Collector:     4317 and 4318 from collector_ingress_cidrs and _security_group_ids
# Every group may connect out (GitHub, the license check-in, the database,
# the model provider, the observability vendor).

resource "aws_security_group" "alb" {
  name        = "${var.name}-alb"
  description = "Foxtrail load balancer"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-alb" })
}

resource "aws_vpc_security_group_ingress_rule" "alb" {
  for_each = { for pair in setproduct(local.alb_ingress_cidrs, [80, 443]) : "${pair[0]}-${pair[1]}" => pair }

  security_group_id = aws_security_group.alb.id
  description       = "HTTP and HTTPS from allowed ranges"
  cidr_ipv4         = each.value[0]
  ip_protocol       = "tcp"
  from_port         = each.value[1]
  to_port           = each.value[1]
}

resource "aws_vpc_security_group_egress_rule" "alb_to_foxtrail" {
  security_group_id            = aws_security_group.alb.id
  description                  = "To Foxtrail"
  referenced_security_group_id = aws_security_group.foxtrail.id
  ip_protocol                  = "tcp"
  from_port                    = 8000
  to_port                      = 8000
}

resource "aws_security_group" "foxtrail" {
  name        = "${var.name}-app"
  description = "Foxtrail task"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-app" })
}

resource "aws_vpc_security_group_ingress_rule" "foxtrail_from_alb" {
  security_group_id            = aws_security_group.foxtrail.id
  description                  = "From the load balancer"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 8000
  to_port                      = 8000
}

resource "aws_vpc_security_group_egress_rule" "foxtrail" {
  security_group_id = aws_security_group.foxtrail.id
  description       = "Outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_security_group" "devlake" {
  name        = "${var.name}-devlake"
  description = "DevLake task"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-devlake" })
}

resource "aws_vpc_security_group_ingress_rule" "devlake_from_foxtrail" {
  security_group_id            = aws_security_group.devlake.id
  description                  = "From Foxtrail only"
  referenced_security_group_id = aws_security_group.foxtrail.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

resource "aws_vpc_security_group_egress_rule" "devlake" {
  security_group_id = aws_security_group.devlake.id
  description       = "Outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_security_group" "efs" {
  name        = "${var.name}-efs"
  description = "Foxtrail data file system"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-efs" })
}

resource "aws_vpc_security_group_ingress_rule" "efs_from_foxtrail" {
  security_group_id            = aws_security_group.efs.id
  description                  = "NFS from Foxtrail only"
  referenced_security_group_id = aws_security_group.foxtrail.id
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
}

resource "aws_security_group" "collector" {
  count = var.collector_enabled ? 1 : 0

  name        = "${var.name}-collector"
  description = "OpenTelemetry Collector task"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-collector" })
}

resource "aws_vpc_security_group_ingress_rule" "collector_cidr" {
  for_each = var.collector_enabled ? { for pair in setproduct(var.collector_ingress_cidrs, [4317, 4318]) : "${pair[0]}-${pair[1]}" => pair } : {}

  security_group_id = aws_security_group.collector[0].id
  description       = "OTLP from allowed ranges"
  cidr_ipv4         = each.value[0]
  ip_protocol       = "tcp"
  from_port         = each.value[1]
  to_port           = each.value[1]
}

resource "aws_vpc_security_group_ingress_rule" "collector_group" {
  for_each = var.collector_enabled ? { for pair in setproduct(var.collector_ingress_security_group_ids, [4317, 4318]) : "${pair[0]}-${pair[1]}" => pair } : {}

  security_group_id            = aws_security_group.collector[0].id
  description                  = "OTLP from allowed groups"
  referenced_security_group_id = each.value[0]
  ip_protocol                  = "tcp"
  from_port                    = each.value[1]
  to_port                      = each.value[1]
}

resource "aws_vpc_security_group_egress_rule" "collector" {
  count = var.collector_enabled ? 1 : 0

  security_group_id = aws_security_group.collector[0].id
  description       = "Outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# Optional: admit Foxtrail and DevLake to your database on 5432.
resource "aws_vpc_security_group_ingress_rule" "database" {
  for_each = var.database_security_group_id == null ? {} : {
    foxtrail = aws_security_group.foxtrail.id
    devlake  = aws_security_group.devlake.id
  }

  security_group_id            = var.database_security_group_id
  description                  = "PostgreSQL from ${var.name} ${each.key}"
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
