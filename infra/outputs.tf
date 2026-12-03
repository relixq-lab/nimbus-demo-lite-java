output "subscription_id" {
  description = "Azure subscription the estate was deployed into."
  value       = data.azurerm_client_config.current.subscription_id
}

output "resource_group_name" {
  description = "Azure Resource Group containing all demo resources."
  value       = azurerm_resource_group.main.name
}

output "frontdoor_url" {
  description = "Azure Front Door edge URL (HTTP-only origin - finding)."
  value       = "https://${azurerm_cdn_frontdoor_endpoint.edge.host_name}"
}

output "function_app_webhook_url" {
  description = "Partner webhook endpoint (POST, HMAC-SHA256 signed)."
  value       = "https://${azurerm_linux_function_app.webhooks.default_hostname}/api/webhooks/partner"
}

output "unauthenticated_quick_export_url" {
  description = "Public Azure Function HTTP Trigger with authLevel ANONYMOUS (finding, synthetic data)."
  value       = "https://${azurerm_linux_function_app.webhooks.default_hostname}/api/quick-export"
}

output "vm_public_ip" {
  description = "Static Public IP of the demo Linux VM."
  value       = azurerm_public_ip.host.ip_address
}

output "vm_fqdn" {
  description = "Public FQDN of the demo Linux VM."
  value       = azurerm_public_ip.host.fqdn
}

output "modern_api_url" {
  description = "Modern payment API behind nginx TLS 1.3 (self-signed ECDSA P-256)."
  value       = "https://${azurerm_public_ip.host.ip_address}/health"
}

output "legacy_tls10_url" {
  description = "Legacy core on TLS 1.0/1.1 + 3DES (finding)."
  value       = "https://${azurerm_public_ip.host.ip_address}:8443/"
}

output "legacy_mysql_endpoint" {
  description = "Legacy MySQL endpoint (public only when enable_legacy_exposure = true)."
  value       = var.enable_legacy_exposure ? "${azurerm_public_ip.host.ip_address}:3306" : "localhost-only (enable_legacy_exposure = false)"
}

output "postgres_fqdn" {
  description = "Azure Database for PostgreSQL Flexible Server 16 FQDN (private, require_secure_transport)."
  value       = azurerm_postgresql_flexible_server.ledger.fqdn
}

output "storage_account_name" {
  description = "Azure Storage Account (Blob settlements + Table paymenttokens)."
  value       = azurerm_storage_account.data.name
}

output "key_vault_uri" {
  description = "Azure Key Vault URI."
  value       = azurerm_key_vault.main.vault_uri
}

output "key_vault_keys" {
  description = "Key Vault keys by role."
  value = {
    data_rsa2048_hsm   = azurerm_key_vault_key.data.id
    partner_rsa2048    = azurerm_key_vault_key.partner_signing.id
    token_ecc_p256     = azurerm_key_vault_key.token_signing.id
    post_quantum_ready = azurerm_key_vault_key.pq_signing.id
  }
}

output "legacy_data_disk_id" {
  description = "20 GB legacy data disk attached at LUN 10."
  value       = azurerm_managed_disk.legacy_data.id
}
