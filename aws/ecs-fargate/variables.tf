# The values most installs set are in terraform.tfvars.example. Everything
# else has a default; each number the size picks can be overridden alone.

variable "region" {
  description = "AWS Region to run in, such as us-east-1."
  type        = string
}

variable "size" {
  description = "small (5 to 50 seats), medium (50 to 250) or large (250 to 1,000). See SIZES.md."
  type        = string
  default     = "small"

  validation {
    condition     = contains(["small", "medium", "large"], var.size)
    error_message = "size is small, medium or large."
  }
}

variable "public_url" {
  description = "Foxtrail's https:// address, such as https://foxtrail.acme.example.com. Terraform makes a certificate for its host name unless certificate_arn is set."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/?$", var.public_url))
    error_message = "public_url must be an https:// address with no path, such as https://foxtrail.acme.example.com."
  }
}

variable "github_app_id" {
  description = "Your GitHub App's numeric id."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.github_app_id))
    error_message = "github_app_id is the GitHub App's numeric id."
  }
}

variable "initial_admin_email" {
  description = "The first administrator's email address. The password is generated: see the initial_admin_password output."
  type        = string
}

variable "name" {
  description = "Name prefix for every resource. Change it to run a second Foxtrail in the same account and Region."
  type        = string
  default     = "foxtrail"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,19}$", var.name))
    error_message = "name is 1 to 20 lower-case letters, digits and hyphens, starting with a letter (it prefixes load balancer and database names)."
  }
}

variable "tags" {
  description = "Tags added to every resource."
  type        = map(string)
  default     = {}
}

# DNS and certificate

variable "route53_zone_id" {
  description = "A Route 53 public hosted zone for public_url's host. Set: Terraform adds the certificate's validation record and the host's alias record itself. Null: you add both records at your DNS provider (README steps 2 and 5)."
  type        = string
  default     = null
}

variable "certificate_arn" {
  description = "An issued ACM certificate for public_url's host, in this Region. Null: Terraform requests one with DNS validation."
  type        = string
  default     = null
}

# Network

variable "create_network" {
  description = "true: a new VPC with public and private subnets in two Availability Zones and one NAT gateway. false: use vpc_id and the subnet ids below."
  type        = bool
  default     = true
}

variable "vpc_cidr" {
  description = "The new VPC's address range, with create_network."
  type        = string
  default     = "10.40.0.0/16"
}

variable "vpc_id" {
  description = "With create_network = false: your VPC. It needs DNS resolution and DNS host names on."
  type        = string
  default     = null

  validation {
    condition     = var.create_network || var.vpc_id != null
    error_message = "With create_network = false, set vpc_id."
  }
}

variable "private_subnet_ids" {
  description = "With create_network = false: private subnets in at least two Availability Zones, with outbound HTTPS (a NAT gateway). The tasks, EFS and the database go here."
  type        = list(string)
  default     = []

  validation {
    condition     = var.create_network || length(var.private_subnet_ids) >= 2
    error_message = "With create_network = false, give at least two private subnets in different Availability Zones."
  }
}

variable "public_subnet_ids" {
  description = "With create_network = false and an internet-facing load balancer: public subnets in at least two Availability Zones."
  type        = list(string)
  default     = []

  validation {
    condition     = var.create_network || var.alb_internal || length(var.public_subnet_ids) >= 2
    error_message = "With create_network = false and alb_internal = false, give at least two public subnets for the load balancer."
  }
}

variable "alb_internal" {
  description = "false (default): the load balancer is on the internet, so GitHub webhooks and MCP clients outside your network reach Foxtrail. true: reachable only inside the VPC and the networks joined to it."
  type        = bool
  default     = false
}

variable "allowed_cidrs" {
  description = "Address ranges allowed to reach the load balancer on 80 and 443. Narrowing it from everywhere stops GitHub webhooks unless you add GitHub's hook ranges."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

# Database

variable "database_instance_class" {
  description = "RDS instance class. Null: from size (small db.t4g.medium, medium db.m7g.large, large db.m7g.xlarge)."
  type        = string
  default     = null
}

variable "database_storage_gb" {
  description = "RDS storage in GiB. Null: from size (50, 100, 200). It can grow to twice this on its own (storage autoscaling)."
  type        = number
  default     = null
}

variable "database_multi_az" {
  description = "A standby in a second Availability Zone. Null: from size (small no, medium and large yes)."
  type        = bool
  default     = null
}

variable "database_admin_user" {
  description = "The RDS master user name. Its password is generated."
  type        = string
  default     = "foxtrail_admin"
}

variable "deletion_protection" {
  description = "Deletion protection on the database. Set false, and apply, before terraform destroy."
  type        = bool
  default     = true
}

# Foxtrail

variable "image_tag" {
  description = "Foxtrail image tag. Null: the version this template was tested with."
  type        = string
  default     = null
}

variable "foxtrail_cpu" {
  description = "Override: Foxtrail task CPU units (1024 = 1 vCPU). Null: from size."
  type        = number
  default     = null
}

variable "foxtrail_memory" {
  description = "Override: Foxtrail task memory in MiB. Null: from size."
  type        = number
  default     = null
}

variable "devlake_cpu" {
  description = "Override: DevLake task CPU units. Null: from size."
  type        = number
  default     = null
}

variable "devlake_memory" {
  description = "Override: DevLake task memory in MiB. Null: from size."
  type        = number
  default     = null
}
