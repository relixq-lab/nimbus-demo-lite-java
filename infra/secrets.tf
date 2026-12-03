resource "random_password" "pg_master" {
  length           = 32
  special          = true
  override_special = "!#%^*-_=+"
}

resource "random_password" "webhook_hmac" {
  length  = 48
  special = false
}

resource "random_password" "acquirer_api_key" {
  length  = 40
  special = false
}

# Intentionally weak: legacy MySQL root password is rendered into VM custom_data.
resource "random_password" "legacy_mysql" {
  length  = 20
  special = false
}

resource "azurerm_key_vault_secret" "pg_master" {
  name         = "postgres-master"
  key_vault_id = azurerm_key_vault.main.id
  content_type = "application/json"
  value = jsonencode({
    username = "nimbus_admin"
    password = random_password.pg_master.result
    engine   = "postgresql"
    port     = 5432
  })

  depends_on = [azurerm_role_assignment.deployer_kv_admin]
}

resource "azurerm_key_vault_secret" "webhook_hmac" {
  name         = "webhooks-hmac"
  key_vault_id = azurerm_key_vault.main.id
  content_type = "text/plain"
  value        = random_password.webhook_hmac.result

  depends_on = [azurerm_role_assignment.deployer_kv_admin]
}

resource "azurerm_key_vault_secret" "acquirer_api_key" {
  name         = "acquirer-api-key"
  key_vault_id = azurerm_key_vault.main.id
  content_type = "text/plain"
  value        = random_password.acquirer_api_key.result

  depends_on = [azurerm_role_assignment.deployer_kv_admin]
}

resource "azurerm_key_vault_secret" "partner_config" {
  name         = "partner-config"
  key_vault_id = azurerm_key_vault.main.id
  content_type = "application/json"
  value = jsonencode({
    partner_id       = "acme-acquirer-demo"
    signing_alg      = "RS256"
    signing_key      = azurerm_key_vault_key.partner_signing.name
    webhook_hmac_alg = "HMAC-SHA256"
  })

  depends_on = [azurerm_role_assignment.deployer_kv_admin]
}
