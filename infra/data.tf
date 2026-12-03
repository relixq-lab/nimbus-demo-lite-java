# ---------------------------------------------------------------- Private DNS + PostgreSQL Flexible Server 16

resource "azurerm_private_dns_zone" "postgres" {
  name                = "${local.name}.postgres.database.azure.com"
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.common_tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "postgres" {
  name                  = "${local.name}-pg-vnet-link"
  private_dns_zone_name = azurerm_private_dns_zone.postgres.name
  resource_group_name   = azurerm_resource_group.main.name
  virtual_network_id    = azurerm_virtual_network.main.id
}

resource "azurerm_postgresql_flexible_server" "ledger" {
  name                          = "${local.name}-ledger-${var.unique_suffix}"
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  version                       = "16"
  delegated_subnet_id           = azurerm_subnet.db.id
  private_dns_zone_id           = azurerm_private_dns_zone.postgres.id
  public_network_access_enabled = false
  administrator_login           = "nimbus_admin"
  administrator_password        = random_password.pg_master.result
  storage_mb                    = 32768
  sku_name                      = var.db_sku_name
  backup_retention_days         = 7
  tags                          = local.common_tags

  depends_on = [azurerm_private_dns_zone_virtual_network_link.postgres]
}

resource "azurerm_postgresql_flexible_server_configuration" "require_secure_transport" {
  name      = "require_secure_transport"
  server_id = azurerm_postgresql_flexible_server.ledger.id
  value     = "on"
}

resource "azurerm_postgresql_flexible_server_database" "ledger" {
  name      = "ledger"
  server_id = azurerm_postgresql_flexible_server.ledger.id
  collation = "en_US.utf8"
  charset   = "UTF8"
}

# ---------------------------------------------------------------- Azure Storage (Blob + Table)

resource "azurerm_storage_account" "data" {
  name                            = "st${substr(local.clean_prefix, 0, 12)}${var.unique_suffix}"
  resource_group_name             = azurerm_resource_group.main.name
  location                        = azurerm_resource_group.main.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  tags                            = local.common_tags
}

resource "azurerm_storage_container" "settlements" {
  name                  = "settlements"
  storage_account_id    = azurerm_storage_account.data.id
  container_access_type = "private"
}

resource "azurerm_storage_blob" "settlement_sample" {
  name                   = "2026/settlement-sample.csv"
  storage_account_name   = azurerm_storage_account.data.name
  storage_container_name = azurerm_storage_container.settlements.name
  type                   = "Block"
  content_type           = "text/csv"
  source_content         = "txn_id,merchant_id,amount_usd,currency,status\nTXN-0001,MRC-1001,42.50,USD,SETTLED\nTXN-0002,MRC-1002,13.99,USD,SETTLED\nTXN-0003,MRC-1001,250.00,USD,PENDING\n"
}

resource "azurerm_storage_table" "tokens" {
  name                 = "paymenttokens"
  storage_account_name = azurerm_storage_account.data.name
}
