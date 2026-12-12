output "put_secrets" {
  description = "Puts your license key and GitHub App private key in the Key Vault, from license.key and github-app.pem in the current folder."
  value       = <<-EOT
    az keyvault secret set --vault-name ${azurerm_key_vault.this.name} --name foxtrail-license-key --file license.key
    az keyvault secret set --vault-name ${azurerm_key_vault.this.name} --name foxtrail-github-app-private-key --file github-app.pem
  EOT
}

output "dns_records" {
  description = "The two DNS records for your host. Create them before binding the domain."
  value = {
    cname = {
      name  = local.public_host
      type  = "CNAME"
      value = "${var.name}.${azurerm_container_app_environment.this.default_domain}"
    }
    txt = {
      name  = "asuid.${local.public_host}"
      type  = "TXT"
      value = azurerm_container_app_environment.this.custom_domain_verification_id
    }
  }
}

output "bind_domain" {
  description = "Adds your host to the Foxtrail app and binds a free managed certificate to it. Run once the app exists and the DNS records resolve."
  value       = <<-EOT
    az containerapp hostname add --resource-group ${local.resource_group} --name ${var.name} --hostname ${local.public_host}
    az containerapp hostname bind --resource-group ${local.resource_group} --name ${var.name} --hostname ${local.public_host} \
      --environment ${azurerm_container_app_environment.this.name} --validation-method CNAME
  EOT
}

output "initial_admin_password" {
  description = "Shows the first administrator's one-time password."
  value       = "az keyvault secret show --vault-name ${azurerm_key_vault.this.name} --name foxtrail-initial-admin-password --query value -o tsv"
}

output "foxtrail_fqdn" {
  description = "The Foxtrail app's own address (your CNAME points here). Null until secrets_ready."
  value       = var.secrets_ready ? azurerm_container_app.foxtrail[0].ingress[0].fqdn : null
}

output "database_host" {
  description = "The database server's host name (private, resolvable in the VNet)."
  value       = module.database.fqdn
}

output "key_vault_name" {
  description = "The Key Vault holding every secret."
  value       = azurerm_key_vault.this.name
}

output "resource_group_name" {
  description = "The resource group."
  value       = local.resource_group
}

output "sizing" {
  description = "What the size resolved to."
  value = {
    workload_profile_type = local.workload_profile_type
    foxtrail              = "${local.foxtrail_cpu} vCPU, ${local.foxtrail_memory}"
    zoekt                 = "${local.zoekt_cpu} vCPU, ${local.zoekt_memory}"
    devlake               = "${local.devlake_cpu} vCPU, ${local.devlake_memory}"
    data_share_gib        = local.data_share_gib
    database_sku_name     = module.database.sku_name
    database_storage_mb   = module.database.storage_mb
    database_ha           = module.database.high_availability
  }
}
