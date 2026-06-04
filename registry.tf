# SIE AKS Cluster - Azure Container Registry
#
# Docker image repository for SIE images.

# =============================================================================
# Container Registry
# =============================================================================

locals {
  # ACR names must be alphanumeric and globally unique
  acr_name = var.create_container_registry ? replace("${var.cluster_name}${local.name_suffixes.acr}", "-", "") : null

  acr_login_server = var.create_container_registry ? azurerm_container_registry.sie[0].login_server : null

  acr_server_repository_url  = local.acr_login_server != null ? "${local.acr_login_server}/sie-server" : null
  acr_gateway_repository_url = local.acr_login_server != null ? "${local.acr_login_server}/sie-gateway" : null
  acr_config_repository_url  = local.acr_login_server != null ? "${local.acr_login_server}/sie-config" : null
}

resource "azurerm_container_registry" "sie" {
  count = var.create_container_registry ? 1 : 0

  name                = local.acr_name
  resource_group_name = local.rg_name
  location            = local.rg_location
  sku                 = var.acr_sku
  admin_enabled       = false
  tags                = local.resource_tags

  # Note: ACR cleanup/retention policies require Premium SKU.
  # For Standard SKU, use `az acr purge` tasks for image cleanup.
  # See: https://learn.microsoft.com/en-us/azure/container-registry/container-registry-auto-purge
}
