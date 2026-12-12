# Plan-only tests with a mocked Azure provider: no Azure account needed.
# Run from azure/container-apps:  terraform init -backend=false && terraform test
#
# The expected Foxtrail settings come from scripts/expected/foxtrail-env.txt,
# the same list the chart's and the ECS module's tests read.

mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      tenant_id       = "11111111-2222-3333-4444-bbbbbbbbbbbb"
      object_id       = "11111111-2222-3333-4444-cccccccccccc"
      subscription_id = "11111111-2222-3333-4444-aaaaaaaaaaaa"
    }
  }
  mock_data "azurerm_key_vault_secrets" {
    defaults = {
      names = ["foxtrail-license-key", "foxtrail-github-app-private-key"]
    }
  }
}

mock_provider "random" {}

variables {
  public_url          = "https://foxtrail.acme.example.com"
  github_app_id       = "123456"
  initial_admin_email = "platform-admin@acme.example.com"

  # Parsed lines of scripts/expected/foxtrail-env.txt: [NAME, SOURCE, WHEN].
  expected_env = [
    for line in split("\n", file("../../scripts/expected/foxtrail-env.txt")) :
    split(" ", line) if line != "" && !startswith(line, "#")
  ]
}

run "small_first_apply" {
  command = plan

  variables {
    size          = "small"
    secrets_ready = false
  }

  assert {
    condition     = length(azurerm_container_app.foxtrail) == 0 && length(azurerm_container_app.devlake) == 0
    error_message = "Without secrets_ready, no container apps."
  }

  assert {
    condition     = one([for p in azurerm_container_app_environment.this.workload_profile : p.workload_profile_type if p.name == "foxtrail"]) == "D4"
    error_message = "small runs on a D4 workload profile."
  }

  assert {
    condition     = azurerm_storage_share.data.quota == 128 && azurerm_storage_share.data.enabled_protocol == "NFS"
    error_message = "small: a 128 GiB NFS share."
  }

  assert {
    condition     = azurerm_storage_account.data.account_kind == "FileStorage" && azurerm_storage_account.data.account_tier == "Premium" && !azurerm_storage_account.data.https_traffic_only_enabled
    error_message = "NFS needs a Premium FileStorage account with secure transfer off."
  }

  assert {
    condition     = module.database.sku_name == "B_Standard_B2ms" && module.database.storage_mb == 65536 && !module.database.high_availability
    error_message = "small: Burstable B2ms, 64 GiB, no standby."
  }

  # Key Vault has no empty secrets: Terraform writes only the generated ones,
  # never the license key or the GitHub App key.
  assert {
    condition = toset(keys(azurerm_key_vault_secret.generated)) == toset([
      "foxtrail-database-url", "foxtrail-session-secret", "foxtrail-initial-admin-password",
      "devlake-database-url", "devlake-encryption-secret", "database-admin-url",
      "foxtrail-db-password", "devlake-db-password",
    ])
    error_message = "Terraform must write exactly the generated secrets."
  }

  assert {
    condition     = !contains(keys(azurerm_key_vault_secret.generated), "foxtrail-license-key") && !contains(keys(azurerm_key_vault_secret.generated), "foxtrail-github-app-private-key")
    error_message = "The license key and the GitHub App key never pass through Terraform."
  }

  assert {
    condition     = random_password.devlake_encryption.length == 128 && !random_password.devlake_encryption.lower && !random_password.devlake_encryption.numeric && !random_password.devlake_encryption.special
    error_message = "DevLake's encryption secret is 128 upper-case letters."
  }
}

run "small_apps" {
  command = plan

  variables {
    size          = "small"
    secrets_ready = true
  }

  assert {
    condition     = length(azurerm_container_app.foxtrail) == 1 && length(azurerm_container_app.devlake) == 1
    error_message = "With secrets_ready, both apps."
  }

  assert {
    condition = toset([
      for e in one([for c in azurerm_container_app.foxtrail[0].template[0].container : c if c.name == "foxtrail"]).env : e.name if e.secret_name == null
      ]) == toset([
      for e in var.expected_env : e[0] if e[1] == "value" && contains(["all", "password"], e[2])
    ])
    error_message = "Foxtrail's plain environment differs from scripts/expected/foxtrail-env.txt (password sign-in)."
  }

  assert {
    condition = toset([
      for e in one([for c in azurerm_container_app.foxtrail[0].template[0].container : c if c.name == "foxtrail"]).env : e.name if e.secret_name != null
      ]) == toset([
      for e in var.expected_env : e[0] if contains(["secret", "optional-secret"], e[1]) && contains(["all", "password"], e[2]) && !contains(["FOXTRAIL_GITHUB_WEBHOOK_SECRET", "FOXTRAIL_MODEL_API_KEY"], e[0])
    ])
    error_message = "Foxtrail's secret settings differ from scripts/expected/foxtrail-env.txt (password sign-in, without the optional webhook and model keys)."
  }

  assert {
    condition = toset([for s in azurerm_container_app.foxtrail[0].secret : s.name]) == toset([
      "foxtrail-database-url", "foxtrail-session-secret", "foxtrail-license-key",
      "foxtrail-github-app-private-key", "foxtrail-initial-admin-password",
      "database-admin-url", "foxtrail-db-password", "devlake-db-password",
    ])
    error_message = "Foxtrail's app references exactly its Key Vault secrets."
  }

  assert {
    condition     = one([for c in azurerm_container_app.foxtrail[0].template[0].container : c if c.name == "foxtrail"]).cpu == 1.5 && one([for c in azurerm_container_app.foxtrail[0].template[0].container : c if c.name == "zoekt"]).cpu == 0.5
    error_message = "small: Foxtrail 1.5 vCPU and zoekt 0.5 vCPU."
  }

  assert {
    condition     = azurerm_container_app.foxtrail[0].template[0].min_replicas == 1 && azurerm_container_app.foxtrail[0].template[0].max_replicas == 1
    error_message = "Exactly one Foxtrail copy."
  }

  assert {
    condition     = azurerm_container_app.foxtrail[0].template[0].volume[0].storage_type == "NfsAzureFile"
    error_message = "/data is the NFS share."
  }

  assert {
    condition     = azurerm_container_app.foxtrail[0].template[0].init_container[0].image == "postgres:16.16" && strcontains(one([for e in azurerm_container_app.foxtrail[0].template[0].init_container[0].env : e.value if e.name == "CREATE_SQL"]), "CREATE DATABASE foxtrail")
    error_message = "The init container runs database/create.sql with postgres 16."
  }

  assert {
    condition     = azurerm_container_app.foxtrail[0].ingress[0].external_enabled && azurerm_container_app.foxtrail[0].ingress[0].target_port == 8000
    error_message = "Foxtrail: external ingress on 8000."
  }

  assert {
    condition     = !azurerm_container_app.devlake[0].ingress[0].external_enabled && azurerm_container_app.devlake[0].ingress[0].target_port == 8080
    error_message = "DevLake: internal ingress only, on 8080."
  }
}

run "medium" {
  command = plan

  variables {
    size          = "medium"
    secrets_ready = true
  }

  assert {
    condition     = one([for p in azurerm_container_app_environment.this.workload_profile : p.workload_profile_type if p.name == "foxtrail"]) == "D8"
    error_message = "medium runs on a D8 workload profile."
  }

  assert {
    condition     = one([for c in azurerm_container_app.foxtrail[0].template[0].container : c if c.name == "foxtrail"]).memory == "12Gi" && azurerm_storage_share.data.quota == 256
    error_message = "medium: Foxtrail 12 GiB and a 256 GiB share."
  }

  assert {
    condition     = module.database.sku_name == "GP_Standard_D2ds_v5" && module.database.storage_mb == 131072 && module.database.high_availability
    error_message = "medium: General Purpose D2ds_v5, 128 GiB, zone-redundant standby."
  }
}

run "large" {
  command = plan

  variables {
    size          = "large"
    secrets_ready = true
  }

  assert {
    condition     = one([for p in azurerm_container_app_environment.this.workload_profile : p.workload_profile_type if p.name == "foxtrail"]) == "D16"
    error_message = "large runs on a D16 workload profile."
  }

  assert {
    condition     = module.database.sku_name == "GP_Standard_D4ds_v5" && module.database.storage_mb == 262144 && module.database.high_availability
    error_message = "large: General Purpose D4ds_v5, 256 GiB, zone-redundant standby."
  }
}

run "override_one_number" {
  command = plan

  variables {
    size           = "small"
    data_share_gib = 512
  }

  assert {
    condition     = azurerm_storage_share.data.quota == 512 && one([for p in azurerm_container_app_environment.this.workload_profile : p.workload_profile_type if p.name == "foxtrail"]) == "D4"
    error_message = "data_share_gib overrides only the share."
  }
}

run "existing_network_needs_ids" {
  command = plan

  variables {
    create_network = false
    vnet_id        = "/subscriptions/11111111-2222-3333-4444-aaaaaaaaaaaa/resourceGroups/acme-network-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet"
    apps_subnet_id = "/subscriptions/11111111-2222-3333-4444-aaaaaaaaaaaa/resourceGroups/acme-network-rg/providers/Microsoft.Network/virtualNetworks/acme-vnet/subnets/apps"
  }

  expect_failures = [var.database_subnet_id]
}
