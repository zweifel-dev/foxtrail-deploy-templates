# Foxtrail on one EC2 VM: Ubuntu 24.04 with Docker Compose
# (generic/docker-vm/install.sh), a data disk for every Docker volume with
# daily snapshots, an Elastic IP, Session Manager instead of SSH, and
# optionally PostgreSQL 16 on RDS.

locals {
  # SIZES.md, "One VM (Docker)": 4 vCPU/16 GiB/150 GiB and 8/32/350. The
  # database rows match aws/eks.
  sizes = {
    small = {
      instance_type  = "m7i.xlarge"
      data_volume_gb = 150
      database       = "on_vm"
      db_class       = "db.t4g.medium"
      db_storage_gb  = 50
      db_multi_az    = false
    }
    medium = {
      instance_type  = "m7i.2xlarge"
      data_volume_gb = 350
      database       = "managed"
      db_class       = "db.m7g.large"
      db_storage_gb  = 100
      db_multi_az    = true
    }
  }
  s = local.sizes[var.size]

  instance_type  = coalesce(var.instance_type, local.s.instance_type)
  data_volume_gb = coalesce(var.data_volume_gb, local.s.data_volume_gb)
  managed_db     = coalesce(var.database, local.s.database) == "managed"
  database = {
    instance_class = coalesce(var.database_instance_class, local.s.db_class)
    storage_gb     = coalesce(var.database_storage_gb, local.s.db_storage_gb)
    multi_az       = var.database_multi_az != null ? var.database_multi_az : local.s.db_multi_az
  }

  host = regex("^https://([^/:]+)", var.public_url)[0]
}

data "aws_partition" "current" {}

# Canonical's current Ubuntu 24.04 LTS server image for amd64 with gp3
# root disks. A newer image later does not replace the VM (ignore_changes).
data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}
