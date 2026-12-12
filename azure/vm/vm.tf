# The VM: Ubuntu 24.04 LTS on amd64, a Premium SSD data disk that becomes
# /var/lib/docker before Docker is installed, a static public IP, and
# ports 80 and 443 open. No SSH from the internet.

resource "random_password" "admin" {
  count       = var.admin_ssh_public_key == null ? 1 : 0
  length      = 32
  special     = false
  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "azurerm_public_ip" "this" {
  name                = "${var.name}-ip"
  resource_group_name = local.resource_group
  location            = var.location
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = var.zone == null ? null : [var.zone]
  tags                = var.tags
}

resource "azurerm_network_security_group" "this" {
  name                = "${var.name}-nsg"
  resource_group_name = local.resource_group
  location            = var.location
  tags                = var.tags

  # 80 for Let's Encrypt's HTTP challenge and the redirect, 443 for Foxtrail.
  # Nothing else from the internet: Azure's default rules deny it.
  security_rule {
    name                       = "web"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_ranges    = ["80", "443"]
    source_address_prefixes    = var.allowed_cidrs
    destination_address_prefix = "*"
  }
}

resource "azurerm_network_interface" "this" {
  name                = "${var.name}-nic"
  resource_group_name = local.resource_group
  location            = var.location
  tags                = var.tags

  ip_configuration {
    name                          = "primary"
    subnet_id                     = local.vm_subnet_id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.this.id
  }
}

resource "azurerm_network_interface_security_group_association" "this" {
  network_interface_id      = azurerm_network_interface.this.id
  network_security_group_id = azurerm_network_security_group.this.id
}

locals {
  # Read by the bootstrap script (bootstrap.sh) through its systemd unit.
  bootstrap_env = {
    FOXTRAIL_VAULT_URI           = azurerm_key_vault.this.vault_uri
    FOXTRAIL_TEMPLATES_REF       = var.templates_ref
    FOXTRAIL_HOST                = local.public_host
    FOXTRAIL_GITHUB_APP_ID       = var.github_app_id
    FOXTRAIL_ADMIN_EMAIL         = var.initial_admin_email
    FOXTRAIL_DATABASE_HOST       = local.managed_database ? module.database[0].fqdn : ""
    FOXTRAIL_DATABASE_ADMIN_USER = local.managed_database ? module.database[0].administrator_login : ""
  }

  custom_data = templatefile("${path.module}/cloud-init.yaml.tftpl", {
    bootstrap_env    = join("\n", [for k in sort(keys(local.bootstrap_env)) : "${k}=${local.bootstrap_env[k]}"])
    bootstrap_script = file("${path.module}/bootstrap.sh")
  })
}

resource "azurerm_linux_virtual_machine" "this" {
  name                            = var.name
  resource_group_name             = local.resource_group
  location                        = var.location
  size                            = local.vm_size
  zone                            = var.zone
  admin_username                  = "foxtrail"
  admin_password                  = var.admin_ssh_public_key == null ? random_password.admin[0].result : null
  disable_password_authentication = var.admin_ssh_public_key != null
  network_interface_ids           = [azurerm_network_interface.this.id]
  custom_data                     = base64encode(local.custom_data)
  tags                            = var.tags

  dynamic "admin_ssh_key" {
    for_each = var.admin_ssh_public_key == null ? [] : [var.admin_ssh_public_key]
    content {
      username   = "foxtrail"
      public_key = admin_ssh_key.value
    }
  }

  identity {
    type = "SystemAssigned"
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = 64
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  boot_diagnostics {}

  lifecycle {
    # A change to cloud-init would replace the VM and its OS disk, where
    # /opt/foxtrail/compose/.env keeps the generated secrets. Upgrade in
    # place instead (README, Upgrade).
    ignore_changes = [custom_data]
  }
}

resource "azurerm_managed_disk" "data" {
  name                 = "${var.name}-data"
  resource_group_name  = local.resource_group
  location             = var.location
  storage_account_type = "Premium_LRS"
  create_option        = "Empty"
  disk_size_gb         = local.data_disk_gib
  zone                 = var.zone
  tags                 = var.tags
}

# LUN 0: bootstrap.sh finds it at /dev/disk/azure/data/by-lun/0.
resource "azurerm_virtual_machine_data_disk_attachment" "data" {
  managed_disk_id    = azurerm_managed_disk.data.id
  virtual_machine_id = azurerm_linux_virtual_machine.this.id
  lun                = 0
  caching            = "ReadOnly"
}

# Sign in through Bastion with your Microsoft Entra account
# (az network bastion ssh --auth-type AAD).
resource "azurerm_virtual_machine_extension" "entra_login" {
  name                       = "AADSSHLoginForLinux"
  virtual_machine_id         = azurerm_linux_virtual_machine.this.id
  publisher                  = "Microsoft.Azure.ActiveDirectory"
  type                       = "AADSSHLoginForLinux"
  type_handler_version       = "1.0"
  auto_upgrade_minor_version = true
  tags                       = var.tags
}

resource "azurerm_role_assignment" "caller_vm_login" {
  scope                = azurerm_linux_virtual_machine.this.id
  role_definition_name = "Virtual Machine Administrator Login"
  principal_id         = data.azurerm_client_config.current.object_id
}
