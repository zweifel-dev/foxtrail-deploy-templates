output "database_host" {
  description = "The database server's host name (private, resolvable in the cluster's VNet)."
  value       = module.database.fqdn
}

output "database_admin_user" {
  description = "The database administrator. setup.sh --database-admin-user."
  value       = module.database.administrator_login
}

output "database_admin_password" {
  description = "The database administrator's generated password. setup.sh reads it from DATABASE_ADMIN_PASSWORD."
  value       = module.database.administrator_password
  sensitive   = true
}

output "database_sku" {
  description = "The database's compute, storage and high availability."
  value = {
    sku_name          = module.database.sku_name
    storage_mb        = module.database.storage_mb
    high_availability = module.database.high_availability
  }
}

output "key_vault_name" {
  description = "The Key Vault."
  value       = azurerm_key_vault.this.name
}

output "key_vault_id" {
  description = "The Key Vault's resource id, for az aks approuting update --attach-kv."
  value       = azurerm_key_vault.this.id
}

output "certificate_uri" {
  description = "ingress.azure.keyVaultCertificateUri in values.yaml, once you have put the certificate foxtrail-tls in the vault."
  value       = "${azurerm_key_vault.this.vault_uri}certificates/foxtrail-tls"
}

output "put_secrets" {
  description = "Puts your license key and GitHub App private key in the Key Vault, from license.key and github-app.pem in the current folder."
  value       = <<-EOT
    az keyvault secret set --vault-name ${azurerm_key_vault.this.name} --name foxtrail-license-key --file license.key
    az keyvault secret set --vault-name ${azurerm_key_vault.this.name} --name foxtrail-github-app-private-key --file github-app.pem
  EOT
}

output "next_steps" {
  description = "The commands after terraform apply, in order. Run them from azure/aks."
  value       = <<-EOT
    # 1. Let the application routing add-on read certificates from the vault.
    az aks approuting update --resource-group ${var.aks_resource_group_name} --name ${var.aks_cluster_name} \
      --enable-kv --attach-kv ${azurerm_key_vault.this.id}

    # 2. Put the TLS certificate for your host in the vault (a .pfx, or a .pem with the key).
    az keyvault certificate import --vault-name ${azurerm_key_vault.this.name} --name foxtrail-tls --file foxtrail-tls.pfx

    # 3. In values.yaml, set ingress.azure.keyVaultCertificateUri: ${azurerm_key_vault.this.vault_uri}certificates/foxtrail-tls

    # 4. Create the Secrets and install.
    az aks get-credentials --resource-group ${var.aks_resource_group_name} --name ${var.aks_cluster_name}
    DATABASE_ADMIN_PASSWORD="$(terraform output -raw database_admin_password)" ../../generic/kubernetes/setup.sh \
      --license-key license.key --github-app-key github-app.pem \
      --database-host ${module.database.fqdn} --database-admin-user ${module.database.administrator_login}
    helm install foxtrail ../../charts/foxtrail -n foxtrail -f values.yaml
  EOT
}
