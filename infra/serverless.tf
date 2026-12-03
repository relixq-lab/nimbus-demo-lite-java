# Azure Functions Linux Consumption App running Java 21 (webhook-receiver & quick-export)

locals {
  function_zip_path = "${local.artifacts_dir}/nimbus-azure-functions.zip"
}

resource "azurerm_service_plan" "functions" {
  name                = "${local.name}-func-plan"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  os_type             = "Linux"
  sku_name            = "Y1"
  tags                = local.common_tags
}

resource "azurerm_linux_function_app" "webhooks" {
  name                        = "${local.name}-func-${var.unique_suffix}"
  resource_group_name         = azurerm_resource_group.main.name
  location                    = azurerm_resource_group.main.location
  service_plan_id             = azurerm_service_plan.functions.id
  storage_account_name        = azurerm_storage_account.data.name
  storage_account_access_key  = azurerm_storage_account.data.primary_access_key
  functions_extension_version = "~4"
  https_only                  = true
  zip_deploy_file             = fileexists(local.function_zip_path) ? local.function_zip_path : null
  tags                        = local.common_tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.workload.id]
  }

  site_config {
    application_stack {
      java_version = "21"
    }
  }

  app_settings = {
    "FUNCTIONS_WORKER_RUNTIME" = "java"
    "AZURE_CLIENT_ID"          = azurerm_user_assigned_identity.workload.client_id
    "KEY_VAULT_URI"            = azurerm_key_vault.main.vault_uri
    "WEBHOOK_SECRET_NAME"      = azurerm_key_vault_secret.webhook_hmac.name
    "STORAGE_TABLE_ENDPOINT"   = azurerm_storage_account.data.primary_table_endpoint
    "EVENTS_TABLE"             = azurerm_storage_table.tokens.name
  }
}
