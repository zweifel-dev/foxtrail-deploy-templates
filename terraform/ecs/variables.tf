# Inputs of the Foxtrail ECS module. Secrets are never variables: the module
# reads them from AWS Secrets Manager by ARN.

variable "name" {
  description = "Name prefix for every resource."
  type        = string
  default     = "foxtrail"
}

variable "tags" {
  description = "Tags added to every resource that takes them."
  type        = map(string)
  default     = {}
}

# Network

variable "vpc_id" {
  description = "The VPC to run in."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnets for the tasks and the EFS mount targets, one per Availability Zone. They need outbound HTTPS (a NAT gateway or VPC endpoints)."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 1
    error_message = "Give at least one private subnet."
  }
}

variable "alb_subnet_ids" {
  description = "Subnets for the load balancer, in at least two Availability Zones. Private subnets for an internal load balancer, public ones for an internet-facing one."
  type        = list(string)

  validation {
    condition     = length(var.alb_subnet_ids) >= 2
    error_message = "An Application Load Balancer needs subnets in at least two Availability Zones."
  }
}

variable "alb_internal" {
  description = "true: the load balancer is reachable only inside your network, and GitHub webhooks cannot arrive (repositories refresh on the schedule). false: internet-facing."
  type        = bool
  default     = true
}

variable "alb_ingress_cidrs" {
  description = "Address ranges allowed to reach the load balancer on 80 and 443. Default: the VPC's own range."
  type        = list(string)
  default     = null
}

variable "certificate_arn" {
  description = "ACM certificate for the public URL's host name."
  type        = string
}

# Foxtrail

variable "public_url" {
  description = "FOXTRAIL_PUBLIC_URL: the https:// address people and MCP clients use."
  type        = string

  validation {
    condition     = can(regex("^https://[^/]+/?$", var.public_url))
    error_message = "public_url must be an https:// address with no path, such as https://foxtrail.acme.example.com."
  }
}

variable "image_repository" {
  description = "Foxtrail image repository."
  type        = string
  default     = "ghcr.io/zweifel-dev/foxtrail"
}

variable "image_tag" {
  description = "Foxtrail image tag. The default is the version this module was tested with."
  type        = string
  default     = "0.2.0"

  validation {
    condition     = var.image_tag != "" && var.image_tag != "latest"
    error_message = "Pin image_tag to a release; latest is not allowed."
  }
}

variable "repository_credentials_arn" {
  description = "Secrets Manager secret with username and password for a private registry. Null for a public image or ECR."
  type        = string
  default     = null
}

variable "secret_arn" {
  description = "Secrets Manager secret (JSON) holding Foxtrail's secret settings, each under a key named as the variable, such as FOXTRAIL_DATABASE_URL."
  type        = string
}

variable "secret_env_names" {
  description = "The keys the secret holds. ECS refuses to start a task whose secret lacks a key it names, so list exactly the keys present."
  type        = list(string)
  default = [
    "FOXTRAIL_DATABASE_URL",
    "FOXTRAIL_SESSION_SECRET",
    "FOXTRAIL_LICENSE_KEY",
    "FOXTRAIL_GITHUB_APP_PRIVATE_KEY",
    "FOXTRAIL_INITIAL_ADMIN_PASSWORD",
  ]

  validation {
    condition = alltrue([
      for required in [
        "FOXTRAIL_DATABASE_URL",
        "FOXTRAIL_SESSION_SECRET",
        "FOXTRAIL_LICENSE_KEY",
        "FOXTRAIL_GITHUB_APP_PRIVATE_KEY",
      ] : contains(var.secret_env_names, required)
    ])
    error_message = "secret_env_names must include FOXTRAIL_DATABASE_URL, FOXTRAIL_SESSION_SECRET, FOXTRAIL_LICENSE_KEY and FOXTRAIL_GITHUB_APP_PRIVATE_KEY."
  }

  validation {
    condition     = var.auth_mode != "microsoft" || contains(var.secret_env_names, "FOXTRAIL_OIDC_CLIENT_SECRET")
    error_message = "With auth_mode microsoft, secret_env_names must include FOXTRAIL_OIDC_CLIENT_SECRET."
  }
}

variable "secrets_kms_key_arn" {
  description = "KMS key that encrypts the secrets, when it is not the AWS managed key."
  type        = string
  default     = null
}

variable "github_app_id" {
  description = "FOXTRAIL_GITHUB_APP_ID."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.github_app_id))
    error_message = "github_app_id is the GitHub App's numeric id."
  }
}

variable "initial_admin_email" {
  description = "FOXTRAIL_INITIAL_ADMIN_EMAIL: the first administrator, created at the first start."
  type        = string
}

variable "auth_mode" {
  description = "FOXTRAIL_AUTH_MODE: password, or microsoft (Entra ID single sign-on, a Foxtrail Enterprise feature)."
  type        = string
  default     = "password"

  validation {
    condition     = contains(["password", "microsoft"], var.auth_mode)
    error_message = "auth_mode is password or microsoft."
  }
}

variable "oidc_issuer" {
  description = "FOXTRAIL_OIDC_ISSUER, with auth_mode microsoft."
  type        = string
  default     = null

  validation {
    condition     = var.auth_mode != "microsoft" || (var.oidc_issuer != null && can(regex("^https://", var.oidc_issuer)))
    error_message = "With auth_mode microsoft, set oidc_issuer to the tenant's https:// issuer."
  }
}

variable "oidc_client_id" {
  description = "FOXTRAIL_OIDC_CLIENT_ID, with auth_mode microsoft."
  type        = string
  default     = null

  validation {
    condition     = var.auth_mode != "microsoft" || (var.oidc_client_id != null && var.oidc_client_id != "")
    error_message = "With auth_mode microsoft, set oidc_client_id."
  }
}

variable "model_base_url" {
  description = "FOXTRAIL_MODEL_BASE_URL. Null: Foxtrail's default."
  type        = string
  default     = null
}

variable "model_id" {
  description = "FOXTRAIL_MODEL_ID. Null: Foxtrail's default."
  type        = string
  default     = null
}

variable "alternate_host" {
  description = "FOXTRAIL_ALTERNATE_HOST: a second host name Foxtrail accepts."
  type        = string
  default     = null
}

variable "devlake_schema" {
  description = "FOXTRAIL_DEVLAKE_SCHEMA: the schema DevLake writes in Foxtrail's database."
  type        = string
  default     = "devlake"
}

variable "delivery_collect_cron" {
  description = "FOXTRAIL_DELIVERY_COLLECT_CRON: when DevLake collects (cron, UTC). Null: Foxtrail's default."
  type        = string
  default     = null
}

variable "delivery_sync_minutes" {
  description = "FOXTRAIL_DELIVERY_SYNC_MINUTES: how often Foxtrail copies DevLake's data. Null: Foxtrail's default."
  type        = number
  default     = null
}

variable "usage_retention_days" {
  description = "FOXTRAIL_USAGE_RETENTION_DAYS. Null: Foxtrail's default."
  type        = number
  default     = null
}

variable "products_enabled" {
  description = "FOXTRAIL_PRODUCTS_ENABLED. Null: Foxtrail's default."
  type        = bool
  default     = null
}

variable "ai_attribution_enabled" {
  description = "FOXTRAIL_AI_ATTRIBUTION_ENABLED. Null: Foxtrail's default."
  type        = bool
  default     = null
}

variable "environment" {
  description = "Any other FOXTRAIL_* settings, as plain values."
  type        = map(string)
  default     = {}
}

variable "foxtrail_cpu" {
  description = "Task CPU units (1024 = 1 vCPU). A starting point, not a measurement."
  type        = number
  default     = 2048
}

variable "foxtrail_memory" {
  description = "Task memory in MiB. A starting point: watch it during the first full sync."
  type        = number
  default     = 8192
}

variable "zoekt_memory_reservation" {
  description = "Memory in MiB reserved for the zoekt container inside the task."
  type        = number
  default     = 1024
}

variable "health_check_grace_seconds" {
  description = "How long ECS ignores failing health checks after a task starts, so the database migration can finish."
  type        = number
  default     = 900
}

variable "liveness_path" {
  description = "The path the foxtrail container's health check asks. /livez answers while the process serves, without checking the database or zoekt."
  type        = string
  default     = "/livez"
}

# DevLake

variable "devlake_image" {
  description = "DevLake image."
  type        = string
  default     = "apache/devlake:v1.0.3-beta18"
}

variable "devlake_secret_arn" {
  description = "Secrets Manager secret (JSON) with keys DB_URL and ENCRYPTION_SECRET."
  type        = string
}

variable "devlake_cpu" {
  description = "DevLake task CPU units."
  type        = number
  default     = 512
}

variable "devlake_memory" {
  description = "DevLake task memory in MiB."
  type        = number
  default     = 2048
}

# Database

variable "database_security_group_id" {
  description = "Your database's security group. When set, the module adds rules that admit 5432 from Foxtrail and DevLake."
  type        = string
  default     = null
}

# Collector

variable "collector_enabled" {
  description = "Run the OpenTelemetry Collector as a service."
  type        = bool
  default     = false
}

variable "collector_config" {
  description = "Which file in collector/ the Collector runs: foxtrail, datadog or newrelic."
  type        = string
  default     = "foxtrail"

  validation {
    condition     = contains(["foxtrail", "datadog", "newrelic"], var.collector_config)
    error_message = "collector_config is foxtrail, datadog or newrelic."
  }
}

variable "collector_image" {
  description = "Collector image."
  type        = string
  default     = "otel/opentelemetry-collector-contrib:0.166.0"
}

variable "collector_secret_arn" {
  description = "Secrets Manager secret (JSON) with FOXTRAIL_OTEL_TOKEN, and DD_API_KEY (datadog) or NEW_RELIC_LICENSE_KEY (newrelic)."
  type        = string
  default     = null

  validation {
    condition     = !var.collector_enabled || var.collector_secret_arn != null
    error_message = "With collector_enabled, set collector_secret_arn."
  }
}

variable "collector_environment" {
  description = "Plain settings for the Collector, such as DD_SITE or NEW_RELIC_OTLP_ENDPOINT."
  type        = map(string)
  default     = {}
}

variable "collector_ingress_cidrs" {
  description = "Address ranges allowed to send OTLP to the Collector on 4317 and 4318."
  type        = list(string)
  default     = []
}

variable "collector_ingress_security_group_ids" {
  description = "Security groups allowed to send OTLP to the Collector on 4317 and 4318."
  type        = list(string)
  default     = []
}

variable "collector_cpu" {
  description = "Collector task CPU units."
  type        = number
  default     = 256
}

variable "collector_memory" {
  description = "Collector task memory in MiB."
  type        = number
  default     = 512
}

# Platform

variable "cluster_arn" {
  description = "An existing ECS cluster. Null: the module creates one."
  type        = string
  default     = null
}

variable "service_discovery_namespace" {
  description = "Private DNS name for Cloud Map, under which DevLake and the Collector are found. Null: <name>.internal."
  type        = string
  default     = null
}

variable "log_retention_days" {
  description = "Days the CloudWatch log groups keep logs."
  type        = number
  default     = 30
}
