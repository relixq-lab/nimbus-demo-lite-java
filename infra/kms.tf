# Azure Key Vault Premium so RelixQ's cryptographic inventory discovers classical
# RSA-2048, ECC P-256, and HSM-backed quantum-resistant (oct-HSM AES-256) keys.

resource "azurerm_key_vault" "main" {
  name                        = "kv-${substr(local.clean_prefix, 0, 12)}-${var.unique_suffix}"
  location                    = azurerm_resource_group.main.location
  resource_group_name         = azurerm_resource_group.main.name
  tenant_id                   = data.azurerm_client_config.current.tenant_id
  sku_name                    = "premium"
  rbac_authorization_enabled  = true
  purge_protection_enabled    = false
  soft_delete_retention_days  = 7
  enabled_for_disk_encryption = true

  tags = local.common_tags
}

resource "azurerm_role_assignment" "deployer_kv_admin" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Administrator"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_key_vault_key" "data" {
  name         = "${local.name}-data"
  key_vault_id = azurerm_key_vault.main.id
  key_type     = "RSA-HSM"
  key_size     = 2048
  key_opts     = ["decrypt", "encrypt", "sign", "unwrapKey", "verify", "wrapKey"]

  rotation_policy {
    automatic {
      time_before_expiry = "P30D"
    }
    expire_after         = "P90D"
    notify_before_expiry = "P29D"
  }

  tags       = merge(local.common_tags, { CryptoRole = "data-encryption" })
  depends_on = [azurerm_role_assignment.deployer_kv_admin]
}

resource "azurerm_key_vault_key" "partner_signing" {
  name         = "${local.name}-partner-rsa2048"
  key_vault_id = azurerm_key_vault.main.id
  key_type     = "RSA"
  key_size     = 2048
  key_opts     = ["sign", "verify"]

  tags       = merge(local.common_tags, { CryptoRole = "partner-signing", Posture = "quantum-vulnerable" })
  depends_on = [azurerm_role_assignment.deployer_kv_admin]
}

resource "azurerm_key_vault_key" "token_signing" {
  name         = "${local.name}-token-p256"
  key_vault_id = azurerm_key_vault.main.id
  key_type     = "EC"
  curve        = "P-256"
  key_opts     = ["sign", "verify"]

  tags       = merge(local.common_tags, { CryptoRole = "token-signing", Posture = "quantum-vulnerable" })
  depends_on = [azurerm_role_assignment.deployer_kv_admin]
}

resource "azurerm_key_vault_key" "pq_signing" {
  name         = "${local.name}-pq-hsm"
  key_vault_id = azurerm_key_vault.main.id
  key_type     = var.pq_key_type
  key_size     = var.pq_key_type == "oct-HSM" ? 256 : (var.pq_key_type == "RSA-HSM" ? 4096 : null)
  curve        = var.pq_key_type == "EC-HSM" ? "P-384" : null
  key_opts     = var.pq_key_type == "oct-HSM" ? ["encrypt", "decrypt", "wrapKey", "unwrapKey"] : ["sign", "verify"]

  tags       = merge(local.common_tags, { CryptoRole = "pq-ready-hsm", Posture = "post-quantum-resistant" })
  depends_on = [azurerm_role_assignment.deployer_kv_admin]
}
