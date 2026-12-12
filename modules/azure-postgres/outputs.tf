output "id" {
  description = "The server's resource id."
  value       = azurerm_postgresql_flexible_server.this.id
}

output "fqdn" {
  description = "The server's host name, resolvable inside the linked VNet."
  value       = azurerm_postgresql_flexible_server.this.fqdn
}

output "administrator_login" {
  description = "The administrator's user name."
  value       = var.administrator_login
}

output "administrator_password" {
  description = "The administrator's generated password."
  value       = random_password.admin.result
  sensitive   = true
}

output "sku_name" {
  description = "The compute tier and size."
  value       = azurerm_postgresql_flexible_server.this.sku_name
}

output "storage_mb" {
  description = "Storage in MiB."
  value       = azurerm_postgresql_flexible_server.this.storage_mb
}

output "high_availability" {
  description = "Whether a zone-redundant standby runs."
  value       = var.high_availability
}
