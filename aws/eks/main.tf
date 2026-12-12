# Foxtrail on Amazon EKS: what Terraform makes beside the cluster you
# already run. The Helm chart (values.yaml) runs Foxtrail and DevLake; this
# folder makes their PostgreSQL 16 on RDS and the ACM certificate the
# load balancer uses.

locals {
  # SIZES.md: PostgreSQL 2 vCPU/4 GiB/50 GiB one zone, 2/8/100 with a
  # standby, 4/16/200 with a standby.
  sizes = {
    small  = { instance_class = "db.t4g.medium", storage_gb = 50, multi_az = false }
    medium = { instance_class = "db.m7g.large", storage_gb = 100, multi_az = true }
    large  = { instance_class = "db.m7g.xlarge", storage_gb = 200, multi_az = true }
  }

  database = {
    instance_class = coalesce(var.database_instance_class, local.sizes[var.size].instance_class)
    storage_gb     = coalesce(var.database_storage_gb, local.sizes[var.size].storage_gb)
    multi_az       = var.database_multi_az != null ? var.database_multi_az : local.sizes[var.size].multi_az
  }

  host = regex("^https://([^/:]+)", var.public_url)[0]

  # The network: from the variables, or read from the cluster.
  cluster    = one(data.aws_eks_cluster.this[*].vpc_config[0])
  vpc_id     = var.vpc_id != null ? var.vpc_id : local.cluster.vpc_id
  subnet_ids = var.database_subnet_ids != null ? var.database_subnet_ids : sort(tolist(local.cluster.subnet_ids))
  client_security_group_ids = distinct(concat(
    var.cluster_name != null ? [local.cluster.cluster_security_group_id] : [],
    var.database_client_security_group_ids,
  ))
}

data "aws_eks_cluster" "this" {
  count = var.cluster_name != null ? 1 : 0
  name  = var.cluster_name
}
