# The two container apps, created once secrets_ready is true.

locals {
  image          = "ghcr.io/zweifel-dev/foxtrail:${var.image_tag}"
  devlake_image  = "apache/devlake:v1.0.3-beta18"
  postgres_image = "postgres:16.16"

  devlake_app_name = "${var.name}-devlake"

  # Plain settings (docs/configuration.md).
  foxtrail_environment = merge(
    {
      FOXTRAIL_PUBLIC_URL          = local.public_url
      FOXTRAIL_GITHUB_APP_ID       = var.github_app_id
      FOXTRAIL_INITIAL_ADMIN_EMAIL = var.initial_admin_email
      FOXTRAIL_AUTH_MODE           = "password"
      # Apps in one environment reach each other by name, on port 80.
      FOXTRAIL_DEVLAKE_URL       = "http://${local.devlake_app_name}"
      FOXTRAIL_ZOEKT_URL         = "http://127.0.0.1:6070"
      FOXTRAIL_DATA_DIR          = "/data"
      FOXTRAIL_PORT              = "8000"
      CTAGS_COMMAND              = "/usr/bin/universal-ctags"
      FOXTRAIL_SCHEDULER_ENABLED = "true"
      FOXTRAIL_DEVLAKE_SCHEMA    = "devlake"
    },
    var.environment,
  )

  # Secret settings: environment variable => Key Vault secret.
  foxtrail_secret_env = {
    FOXTRAIL_DATABASE_URL           = "foxtrail-database-url"
    FOXTRAIL_SESSION_SECRET         = "foxtrail-session-secret"
    FOXTRAIL_LICENSE_KEY            = "foxtrail-license-key"
    FOXTRAIL_GITHUB_APP_PRIVATE_KEY = "foxtrail-github-app-private-key"
    FOXTRAIL_INITIAL_ADMIN_PASSWORD = "foxtrail-initial-admin-password"
  }
  database_init_secret_env = {
    DATABASE_ADMIN_URL   = "database-admin-url"
    FOXTRAIL_DB_PASSWORD = "foxtrail-db-password"
    DEVLAKE_DB_PASSWORD  = "devlake-db-password"
  }
  devlake_secret_env = {
    DB_URL            = "devlake-database-url"
    ENCRYPTION_SECRET = "devlake-encryption-secret"
  }

  # A Key Vault reference: the newest version of the secret.
  secret_uri = { for n in concat(local.generated_secret_names, local.customer_secret_names) : n => "${azurerm_key_vault.this.vault_uri}secrets/${n}" }

  # The database init container: makes /data Foxtrail's (uid 1000), then runs
  # database/create.sql, which changes nothing but the role passwords when
  # run again. The SQL comes in an environment variable.
  database_init_script = <<-SH
    set -e
    chown 1000:1000 /data
    printf '%s\n' "$CREATE_SQL" > /tmp/create.sql
    exec psql "$DATABASE_ADMIN_URL" -q -v foxtrail_password="$FOXTRAIL_DB_PASSWORD" -v devlake_password="$DEVLAKE_DB_PASSWORD" -f /tmp/create.sql
  SH
}

resource "azurerm_container_app" "foxtrail" {
  count                        = var.secrets_ready ? 1 : 0
  name                         = var.name
  resource_group_name          = local.resource_group
  container_app_environment_id = azurerm_container_app_environment.this.id
  revision_mode                = "Single"
  workload_profile_name        = "foxtrail"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.apps.id]
  }

  dynamic "secret" {
    for_each = toset(concat(values(local.foxtrail_secret_env), values(local.database_init_secret_env)))
    content {
      name                = secret.value
      key_vault_secret_id = local.secret_uri[secret.value]
      identity            = azurerm_user_assigned_identity.apps.id
    }
  }

  ingress {
    external_enabled           = true
    target_port                = 8000
    transport                  = "http"
    allow_insecure_connections = false

    dynamic "ip_security_restriction" {
      for_each = contains(var.allowed_cidrs, "0.0.0.0/0") ? [] : var.allowed_cidrs
      content {
        name             = "allow-${ip_security_restriction.key}"
        action           = "Allow"
        ip_address_range = ip_security_restriction.value
      }
    }

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    # Exactly one copy: every Foxtrail process runs the sync runner.
    min_replicas = 1
    max_replicas = 1

    volume {
      name         = "data"
      storage_name = azurerm_container_app_environment_storage.data.name
      storage_type = "NfsAzureFile"
    }

    init_container {
      name    = "database-init"
      image   = local.postgres_image
      cpu     = 0.25
      memory  = "0.5Gi"
      command = ["sh", "-c", local.database_init_script]

      env {
        name  = "CREATE_SQL"
        value = file("${path.module}/../../database/create.sql")
      }

      dynamic "env" {
        for_each = local.database_init_secret_env
        content {
          name        = env.key
          secret_name = env.value
        }
      }

      volume_mounts {
        name = "data"
        path = "/data"
      }
    }

    container {
      name   = "foxtrail"
      image  = local.image
      cpu    = local.foxtrail_cpu
      memory = local.foxtrail_memory
      # No command: the image migrates the database, then serves on 8000.

      dynamic "env" {
        for_each = local.foxtrail_environment
        content {
          name  = env.key
          value = env.value
        }
      }

      dynamic "env" {
        for_each = local.foxtrail_secret_env
        content {
          name        = env.key
          secret_name = env.value
        }
      }

      volume_mounts {
        name = "data"
        path = "/data"
      }

      # The first start migrates the database before the port opens:
      # 90 x 10 seconds = 15 minutes.
      startup_probe {
        transport               = "HTTP"
        port                    = 8000
        path                    = "/livez"
        interval_seconds        = 10
        timeout                 = 5
        failure_count_threshold = 90

        header {
          name  = "Host"
          value = "localhost"
        }
      }

      liveness_probe {
        transport               = "HTTP"
        port                    = 8000
        path                    = "/livez"
        interval_seconds        = 30
        timeout                 = 5
        failure_count_threshold = 3

        header {
          name  = "Host"
          value = "localhost"
        }
      }

      readiness_probe {
        transport               = "HTTP"
        port                    = 8000
        path                    = "/healthz"
        interval_seconds        = 10
        timeout                 = 5
        failure_count_threshold = 3
        success_count_threshold = 1
      }
    }

    # zoekt listens on the loopback address only: nothing outside the app
    # reaches it.
    container {
      name    = "zoekt"
      image   = local.image
      cpu     = local.zoekt_cpu
      memory  = local.zoekt_memory
      command = ["zoekt-webserver", "-index", "/data/index", "-listen", "127.0.0.1:6070", "-rpc", "-html=false"]

      volume_mounts {
        name = "data"
        path = "/data"
      }
    }
  }

  lifecycle {
    precondition {
      condition     = length(setsubtract(local.customer_secret_names, data.azurerm_key_vault_secrets.present[0].names)) == 0
      error_message = "Put the license key and the GitHub App private key in the Key Vault first (terraform output put_secrets), then apply again."
    }
  }

  depends_on = [azurerm_role_assignment.apps, azurerm_key_vault_secret.generated]
}

resource "azurerm_container_app" "devlake" {
  count                        = var.secrets_ready ? 1 : 0
  name                         = local.devlake_app_name
  resource_group_name          = local.resource_group
  container_app_environment_id = azurerm_container_app_environment.this.id
  revision_mode                = "Single"
  workload_profile_name        = "foxtrail"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.apps.id]
  }

  dynamic "secret" {
    for_each = toset(values(local.devlake_secret_env))
    content {
      name                = secret.value
      key_vault_secret_id = local.secret_uri[secret.value]
      identity            = azurerm_user_assigned_identity.apps.id
    }
  }

  # Internal only: DevLake's API has no authentication. Only apps in this
  # environment reach it, over plain HTTP on port 80.
  ingress {
    external_enabled           = false
    target_port                = 8080
    transport                  = "http"
    allow_insecure_connections = true

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    min_replicas = 1
    max_replicas = 1

    container {
      name   = "devlake"
      image  = local.devlake_image
      cpu    = local.devlake_cpu
      memory = local.devlake_memory

      dynamic "env" {
        for_each = {
          PLUGIN_DIR        = "bin/plugins"
          REMOTE_PLUGIN_DIR = "python/plugins"
          MODE              = "release"
          LOGGING_DIR       = "/app/logs"
          TZ                = "UTC"
        }
        content {
          name  = env.key
          value = env.value
        }
      }

      dynamic "env" {
        for_each = local.devlake_secret_env
        content {
          name        = env.key
          secret_name = env.value
        }
      }

      # DevLake migrates at start: allow about 10 minutes. Until Foxtrail's
      # init container has created its role, it restarts; that's expected on
      # the first start.
      startup_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/version"
        interval_seconds        = 10
        timeout                 = 5
        failure_count_threshold = 60
      }

      liveness_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/version"
        interval_seconds        = 30
        timeout                 = 5
        failure_count_threshold = 3
      }
    }
  }

  depends_on = [azurerm_role_assignment.apps, azurerm_key_vault_secret.generated]
}
