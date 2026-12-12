# Inputs of the Foxtrail EKS template. terraform.tfvars.example has the few
# you set; everything else has a default. Secrets are never variables.

variable "region" {
  description = "AWS Region of the cluster, such as us-east-1."
  type        = string
}

variable "size" {
  description = "small (5 to 50 seats), medium (50 to 250) or large (250 to 1,000). Picks the database tier; see SIZES.md. Use the same size in values.yaml."
  type        = string
  default     = "small"

  validation {
    condition     = contains(["small", "medium", "large"], var.size)
    error_message = "size must be small, medium or large."
  }
}

variable "name" {
  description = "Name prefix for every resource, such as acme-foxtrail."
  type        = string
  default     = "foxtrail"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,39}$", var.name))
    error_message = "name must start with a letter and hold only lower-case letters, digits and hyphens (at most 40)."
  }
}

variable "tags" {
  description = "Tags added to every resource that takes them."
  type        = map(string)
  default     = {}
}

variable "public_url" {
  description = "The https:// address people and MCP clients use, such as https://foxtrail.acme.example.com. Its host gets the ACM certificate."
  type        = string

  validation {
    condition     = can(regex("^https://[^/:]+/?$", var.public_url))
    error_message = "public_url must be an https:// address with no path or port, such as https://foxtrail.acme.example.com."
  }
}

# The cluster and its network

variable "cluster_name" {
  description = "Your EKS cluster. Terraform reads its VPC, subnets and cluster security group from it. Leave null to give vpc_id, database_subnet_ids and database_client_security_group_ids instead."
  type        = string
  default     = null

  validation {
    condition     = var.cluster_name != null || (var.vpc_id != null && var.database_subnet_ids != null && length(var.database_client_security_group_ids) > 0)
    error_message = "Give cluster_name, or all of vpc_id, database_subnet_ids and database_client_security_group_ids."
  }
}

variable "vpc_id" {
  description = "The cluster's VPC. Default: read from cluster_name."
  type        = string
  default     = null
}

variable "database_subnet_ids" {
  description = "Private subnets for the database, in at least two Availability Zones. Default: the cluster's own subnets."
  type        = list(string)
  default     = null

  validation {
    condition     = var.database_subnet_ids == null || length(coalesce(var.database_subnet_ids, [])) >= 2
    error_message = "RDS needs subnets in at least two Availability Zones."
  }
}

variable "database_client_security_group_ids" {
  description = "Security groups allowed to reach the database on 5432, besides the cluster security group (which EKS puts on managed node groups and Fargate pods). Add your self-managed nodes' group here."
  type        = list(string)
  default     = []
}

# Certificate

variable "certificate_arn" {
  description = "An ACM certificate you already have for public_url's host. null: Terraform requests one with DNS validation."
  type        = string
  default     = null
}

variable "route53_zone_id" {
  description = "A Route 53 hosted zone for public_url's host. When set, Terraform also writes the certificate's validation record and waits until the certificate is issued. null: add the record yourself (output certificate_validation_record)."
  type        = string
  default     = null
}

# Database. Every value below defaults to the size's.

variable "database_instance_class" {
  description = "RDS instance class. Default from size: small db.t4g.medium, medium db.m7g.large, large db.m7g.xlarge."
  type        = string
  default     = null
}

variable "database_storage_gb" {
  description = "RDS storage in GB (gp3). Default from size: small 50, medium 100, large 200."
  type        = number
  default     = null
}

variable "database_multi_az" {
  description = "A standby in a second Availability Zone. Default from size: false for small, true for medium and large."
  type        = bool
  default     = null
}

variable "database_engine_version" {
  description = "PostgreSQL version. 16 takes RDS's default minor version; minor upgrades then apply in the maintenance window."
  type        = string
  default     = "16"

  validation {
    condition     = can(regex("^16(\\.[0-9]+)?$", var.database_engine_version))
    error_message = "Foxtrail runs on PostgreSQL 16: give 16 or 16.<minor>."
  }
}

variable "database_admin_user" {
  description = "The database administrator's user name. setup.sh uses it to create Foxtrail's database and roles."
  type        = string
  default     = "foxtrail_admin"
}

variable "database_backup_retention_days" {
  description = "Days of automated backups (point-in-time restore)."
  type        = number
  default     = 7

  validation {
    condition     = var.database_backup_retention_days >= 1 && var.database_backup_retention_days <= 35
    error_message = "RDS keeps 1 to 35 days of automated backups."
  }
}

variable "deletion_protection" {
  description = "Protects the database from deletion. Set false and apply before terraform destroy."
  type        = bool
  default     = true
}

variable "database_apply_immediately" {
  description = "Apply database changes (such as a new instance class after a size change) now instead of in the next maintenance window. A change of class restarts the database, or fails over to the standby."
  type        = bool
  default     = false
}
