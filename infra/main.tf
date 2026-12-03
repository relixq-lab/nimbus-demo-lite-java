locals {
  name          = var.project_prefix
  clean_prefix  = replace(var.project_prefix, "-", "")
  apps_dir      = var.apps_dir != "" ? var.apps_dir : "${path.module}/../apps"
  artifacts_dir = var.artifacts_dir != "" ? var.artifacts_dir : "${path.module}/.artifacts"

  common_tags = {
    Project     = var.project_prefix
    Environment = "demo"
    ManagedBy   = "terraform"
    DataClass   = "synthetic"
    Purpose     = "relixq-demo"
  }
}

data "azurerm_client_config" "current" {}

resource "azurerm_resource_group" "main" {
  name     = "${local.name}-rg"
  location = var.azure_location
  tags     = local.common_tags
}
