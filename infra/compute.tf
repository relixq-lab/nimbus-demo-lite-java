resource "azurerm_public_ip" "host" {
  name                = "${local.name}-host-pip"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = "${local.name}-${var.unique_suffix}"
  tags                = local.common_tags
}

resource "azurerm_network_interface" "host" {
  name                = "${local.name}-host-nic"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.common_tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.prod.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.host.id
  }
}

# Intentional finding: unencrypted managed data disk (encryption_at_host_enabled = false).
resource "azurerm_managed_disk" "legacy_data" {
  name                 = "${local.name}-legacy-data"
  location             = azurerm_resource_group.main.location
  resource_group_name  = azurerm_resource_group.main.name
  storage_account_type = "StandardSSD_LRS"
  create_option        = "Empty"
  disk_size_gb         = 20
  tags                 = merge(local.common_tags, { Finding = "legacy-unencrypted-data-disk" })
}

locals {
  host_files = {
    payment_pom        = base64gzip(replace(file("${local.apps_dir}/payment-api/pom.xml"), "\r\n", "\n"))
    payment_app_java   = base64gzip(replace(file("${local.apps_dir}/payment-api/src/main/java/com/nimbus/payment/PaymentApiApplication.java"), "\r\n", "\n"))
    payment_tls_java   = base64gzip(replace(file("${local.apps_dir}/payment-api/src/main/java/com/nimbus/payment/ModernTlsServer.java"), "\r\n", "\n"))
    nginx_modern       = base64gzip(replace(file("${local.apps_dir}/payment-api/nginx-modern.conf"), "\r\n", "\n"))
    nginx_legacy       = base64gzip(replace(file("${local.apps_dir}/legacy-core/nginx-legacy.conf"), "\r\n", "\n"))
    mysql_seed         = base64gzip(replace(file("${local.apps_dir}/legacy-core/mysql-seed.sql"), "\r\n", "\n"))
    legacy_pom         = base64gzip(replace(file("${local.apps_dir}/legacy-core/pom.xml"), "\r\n", "\n"))
    legacy_client_java = base64gzip(replace(file("${local.apps_dir}/legacy-core/src/main/java/com/nimbus/legacy/LegacyClient.java"), "\r\n", "\n"))
    legacy_seeder_java = base64gzip(replace(file("${local.apps_dir}/legacy-core/src/main/java/com/nimbus/legacy/LegacyDatabaseSeeder.java"), "\r\n", "\n"))
    legacy_server_java = base64gzip(replace(file("${local.apps_dir}/legacy-core/src/main/java/com/nimbus/legacy/LegacyTlsServer.java"), "\r\n", "\n"))
    docker_compose = base64gzip(replace(templatefile("${path.module}/templates/docker-compose.yml.tftpl", {
      key_vault_uri          = azurerm_key_vault.main.vault_uri
      token_signing_key_name = azurerm_key_vault_key.token_signing.name
      acquirer_secret_name   = azurerm_key_vault_secret.acquirer_api_key.name
      storage_table_endpoint = azurerm_storage_account.data.primary_table_endpoint
      tokens_table           = azurerm_storage_table.tokens.name
      azure_client_id        = azurerm_user_assigned_identity.workload.client_id
      mysql_bind             = var.enable_legacy_exposure ? "0.0.0.0" : "127.0.0.1"
      mysql_root_password    = random_password.legacy_mysql.result
    }), "\r\n", "\n"))
    bootstrap = base64gzip(replace(file("${path.module}/templates/bootstrap.sh.tftpl"), "\r\n", "\n"))
  }
}

resource "azurerm_linux_virtual_machine" "host" {
  name                            = "${local.name}-host"
  resource_group_name             = azurerm_resource_group.main.name
  location                        = azurerm_resource_group.main.location
  size                            = var.vm_size
  admin_username                  = "azureuser"
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.host.id]
  custom_data                     = base64encode(replace(templatefile("${path.module}/templates/cloud-init.yaml.tftpl", local.host_files), "\r\n", "\n"))
  tags                            = local.common_tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.workload.id]
  }

  admin_ssh_key {
    username   = "azureuser"
    public_key = tls_private_key.vm_ssh.public_key_openssh
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = 30
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server-arm64"
    version   = "latest"
  }
}

resource "tls_private_key" "vm_ssh" {
  algorithm = "ED25519"
}

resource "azurerm_virtual_machine_data_disk_attachment" "legacy_data" {
  managed_disk_id    = azurerm_managed_disk.legacy_data.id
  virtual_machine_id = azurerm_linux_virtual_machine.host.id
  lun                = 10
  caching            = "ReadWrite"
}
