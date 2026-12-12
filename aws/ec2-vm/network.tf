# create_network = true: a small VPC. One public subnet for the VM (it
# reaches the internet through its own public address, so no NAT gateway),
# and with a managed database two private subnets in two zones for RDS.

data "aws_availability_zones" "available" {
  count = var.create_network ? 1 : 0
  state = "available"
}

resource "aws_vpc" "this" {
  count = var.create_network ? 1 : 0

  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = var.name }
}

resource "aws_internet_gateway" "this" {
  count = var.create_network ? 1 : 0

  vpc_id = aws_vpc.this[0].id
  tags   = { Name = var.name }
}

resource "aws_subnet" "public" {
  count = var.create_network ? 1 : 0

  vpc_id            = aws_vpc.this[0].id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 0)
  availability_zone = data.aws_availability_zones.available[0].names[0]

  tags = { Name = "${var.name}-public" }
}

resource "aws_route_table" "public" {
  count = var.create_network ? 1 : 0

  vpc_id = aws_vpc.this[0].id
  tags   = { Name = "${var.name}-public" }
}

resource "aws_route" "internet" {
  count = var.create_network ? 1 : 0

  route_table_id         = aws_route_table.public[0].id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this[0].id
}

resource "aws_route_table_association" "public" {
  count = var.create_network ? 1 : 0

  subnet_id      = aws_subnet.public[0].id
  route_table_id = aws_route_table.public[0].id
}

# Private subnets for RDS: no route out of the VPC.
resource "aws_subnet" "database" {
  count = var.create_network && local.managed_db ? 2 : 0

  vpc_id            = aws_vpc.this[0].id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 10 + count.index)
  availability_zone = data.aws_availability_zones.available[0].names[count.index]

  tags = { Name = "${var.name}-database-${count.index + 1}" }
}

# An existing subnet: its zone places the data disk.
data "aws_subnet" "existing" {
  count = var.create_network ? 0 : 1
  id    = var.subnet_id
}

locals {
  vpc_id              = var.create_network ? aws_vpc.this[0].id : var.vpc_id
  subnet_id           = var.create_network ? aws_subnet.public[0].id : var.subnet_id
  availability_zone   = var.create_network ? aws_subnet.public[0].availability_zone : data.aws_subnet.existing[0].availability_zone
  database_subnet_ids = var.create_network ? aws_subnet.database[*].id : coalesce(var.database_subnet_ids, [])
}
