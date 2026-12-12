output "public_ip" {
  description = "The VM's static public IP: point an A record for your host name at it."
  value       = azurerm_public_ip.this.ip_address
}

output "put_secrets" {
  description = "Puts your license key and GitHub App private key in the Key Vault, from license.key and github-app.pem in the current folder. The VM installs Foxtrail within a minute of both being there."
  value       = <<-EOT
    az keyvault secret set --vault-name ${azurerm_key_vault.this.name} --name foxtrail-license-key --file license.key
    az keyvault secret set --vault-name ${azurerm_key_vault.this.name} --name foxtrail-github-app-private-key --file github-app.pem
  EOT
}

output "progress" {
  description = "Shows the bootstrap's log on the VM, without SSH."
  value       = "az vm run-command invoke --resource-group ${local.resource_group} --name ${azurerm_linux_virtual_machine.this.name} --command-id RunShellScript --scripts 'journalctl -u foxtrail-bootstrap --no-pager | tail -n 50'"
}

output "initial_admin_password" {
  description = "Shows the first administrator's one-time password, without SSH."
  value       = "az vm run-command invoke --resource-group ${local.resource_group} --name ${azurerm_linux_virtual_machine.this.name} --command-id RunShellScript --scripts 'grep ^FOXTRAIL_INITIAL_ADMIN_PASSWORD= /opt/foxtrail/compose/.env' --query 'value[0].message' -o tsv"
}

output "key_vault_name" {
  description = "The Key Vault."
  value       = azurerm_key_vault.this.name
}

output "resource_group_name" {
  description = "The resource group."
  value       = local.resource_group
}

output "database_host" {
  description = "The managed database's host name, or null when PostgreSQL runs on the VM."
  value       = local.managed_database ? module.database[0].fqdn : null
}

output "admin_password" {
  description = "The VM user foxtrail's generated password (null with admin_ssh_public_key). For Bastion; port 22 is closed to the internet."
  value       = var.admin_ssh_public_key == null ? random_password.admin[0].result : null
  sensitive   = true
}

output "sizing" {
  description = "What the size resolved to."
  value = {
    vm_size       = local.vm_size
    data_disk_gib = local.data_disk_gib
    database      = local.database
    database_sku  = local.managed_database ? module.database[0].sku_name : null
  }
}
