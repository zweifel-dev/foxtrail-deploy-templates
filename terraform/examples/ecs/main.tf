# Example root module: Foxtrail on ECS Fargate for the made-up company acme.
# Copy terraform.tfvars.example to terraform.tfvars, fill it in, then:
#
#   terraform init
#   terraform plan
#   terraform apply
#
# Before the first apply, create the database (database/create.sql) and the
# three Secrets Manager secrets (see the README's ECS quick start).

terraform {
  required_version = ">= 1.9"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = { Application = "foxtrail" }
  }
}

variable "region" {
  description = "AWS Region."
  type        = string
}

variable "vpc_id" {
  description = "The VPC to run in."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnets, one per Availability Zone."
  type        = list(string)
}

variable "certificate_arn" {
  description = "ACM certificate for foxtrail's host name."
  type        = string
}

variable "public_url" {
  description = "Foxtrail's https:// address."
  type        = string
}

variable "github_app_id" {
  description = "Your GitHub App's id."
  type        = string
}

variable "initial_admin_email" {
  description = "The first administrator's email address."
  type        = string
}

variable "secret_arn" {
  description = "Secrets Manager secret with Foxtrail's secret settings."
  type        = string
}

variable "devlake_secret_arn" {
  description = "Secrets Manager secret with DB_URL and ENCRYPTION_SECRET."
  type        = string
}

variable "database_security_group_id" {
  description = "Your RDS instance's security group, or null to manage its rules yourself."
  type        = string
  default     = null
}

module "foxtrail" {
  # From your own copy: source = "git::https://github.com/zweifel-dev/foxtrail-deploy-templates.git//terraform/ecs?ref=v0.1.0"
  source = "../../ecs"

  name                = "foxtrail"
  vpc_id              = var.vpc_id
  private_subnet_ids  = var.private_subnet_ids
  alb_subnet_ids      = var.private_subnet_ids
  alb_internal        = true
  certificate_arn     = var.certificate_arn
  public_url          = var.public_url
  github_app_id       = var.github_app_id
  initial_admin_email = var.initial_admin_email
  secret_arn          = var.secret_arn
  devlake_secret_arn  = var.devlake_secret_arn

  database_security_group_id = var.database_security_group_id

  tags = { Team = "platform" }
}

output "alb_dns_name" {
  description = "Point a DNS record for the public URL's host at this name."
  value       = module.foxtrail.alb_dns_name
}

output "alb_zone_id" {
  description = "For a Route 53 alias record."
  value       = module.foxtrail.alb_zone_id
}
