# Azure Front Door Standard with HTTP-only origin on :8080 (intentional plaintext-in-transit finding).

resource "azurerm_cdn_frontdoor_profile" "edge" {
  name                = "${local.name}-afd-${var.unique_suffix}"
  resource_group_name = azurerm_resource_group.main.name
  sku_name            = "Standard_AzureFrontDoor"
  tags                = local.common_tags
}

resource "azurerm_cdn_frontdoor_endpoint" "edge" {
  name                     = "${local.name}-edge-${var.unique_suffix}"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.edge.id
  tags                     = local.common_tags
}

resource "azurerm_cdn_frontdoor_origin_group" "payment_api" {
  name                     = "payment-api-og"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.edge.id

  load_balancing {
    sample_size                 = 4
    successful_samples_required = 3
  }

  health_probe {
    path                = "/health"
    request_type        = "GET"
    protocol            = "Http"
    interval_in_seconds = 60
  }
}

resource "azurerm_cdn_frontdoor_origin" "payment_api" {
  name                           = "payment-api-origin"
  cdn_frontdoor_origin_group_id  = azurerm_cdn_frontdoor_origin_group.payment_api.id
  enabled                        = true
  certificate_name_check_enabled = false
  host_name                      = azurerm_public_ip.host.fqdn
  http_port                      = 8080
  https_port                     = 443
  origin_host_header             = azurerm_public_ip.host.fqdn
  priority                       = 1
  weight                         = 1000
}

resource "azurerm_cdn_frontdoor_route" "default" {
  name                          = "default-route"
  cdn_frontdoor_endpoint_id     = azurerm_cdn_frontdoor_endpoint.edge.id
  cdn_frontdoor_origin_group_id = azurerm_cdn_frontdoor_origin_group.payment_api.id
  cdn_frontdoor_origin_ids      = [azurerm_cdn_frontdoor_origin.payment_api.id]
  supported_protocols           = ["Http", "Https"]
  patterns_to_match             = ["/*"]
  forwarding_protocol           = "HttpOnly"
  link_to_default_domain        = true
  https_redirect_enabled        = true
}
