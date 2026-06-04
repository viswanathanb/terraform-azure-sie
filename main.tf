# SIE AKS Cluster - Infrastructure Module
#
# Azure-only resources: Resource Group, VNet, AKS cluster, node pools,
# Managed Identities, IAM, Azure Container Registry.
# Does NOT include kubernetes or helm providers - those are deployed via Helm.
#
# This module can be applied independently without a running cluster.

# =============================================================================
# Data Sources
# =============================================================================

data "azurerm_client_config" "current" {}

# =============================================================================
# Local Variables
# =============================================================================

locals {
  # ===========================================================================
  # CENTRALIZED NAMING CONVENTION
  # ===========================================================================
  # Suffixes are defined in naming.tf (shared with Python cleanup scripts).
  # Pattern: {cluster_name}{suffix}
  # Tag: sie-cluster={cluster_name} (for resources that support tags)
  #
  # To change naming: edit naming.tf (single source of truth)
  # ===========================================================================
  names = {
    for key, suffix in local.name_suffixes :
    key => "${var.cluster_name}${suffix}"
  }

  resource_group_name = var.resource_group_name != "" ? var.resource_group_name : "${var.cluster_name}-rg"

  rg_name     = var.create_resource_group ? azurerm_resource_group.main[0].name : data.azurerm_resource_group.existing[0].name
  rg_location = var.create_resource_group ? azurerm_resource_group.main[0].location : data.azurerm_resource_group.existing[0].location

  effective_subnet_id = var.create_network ? azurerm_subnet.aks[0].id : var.subnet_id

  resource_tags = merge(var.tags, {
    "project"     = "sie"
    "sie-cluster" = var.cluster_name
    "informationclassification" = "i3"
  })
}

# =============================================================================
# Resource Group
# =============================================================================

resource "azurerm_resource_group" "main" {
  count = var.create_resource_group ? 1 : 0

  name     = local.resource_group_name
  location = var.location
  tags     = local.resource_tags
}

data "azurerm_resource_group" "existing" {
  count = var.create_resource_group ? 0 : 1
  name  = local.resource_group_name
}

# =============================================================================
# Virtual Network
# =============================================================================

resource "azurerm_virtual_network" "main" {
  count = var.create_network ? 1 : 0

  name                = local.names.vnet
  location            = local.rg_location
  resource_group_name = local.rg_name
  address_space       = [var.vnet_address_space]
  tags                = local.resource_tags
}

resource "azurerm_subnet" "aks" {
  count = var.create_network ? 1 : 0

  name                              = local.names.subnet
  resource_group_name               = local.rg_name
  virtual_network_name              = azurerm_virtual_network.main[0].name
  address_prefixes                  = [var.subnet_cidr]
  private_endpoint_network_policies = "Enabled"
}

# =============================================================================
# AKS Cluster
# =============================================================================

resource "azurerm_kubernetes_cluster" "primary" {
  name                = var.cluster_name
  location            = local.rg_location
  resource_group_name = local.rg_name
  node_resource_group = "${local.rg_name}-managed"
  dns_prefix          = var.cluster_name
  kubernetes_version  = var.kubernetes_version
  sku_tier            = var.sku_tier

  automatic_upgrade_channel = var.automatic_upgrade_channel

  # System node pool (inline — AKS requires a default node pool)
  default_node_pool {
    name                 = "system"
    vm_size              = var.system_node_pool.vm_size
    auto_scaling_enabled = true
    min_count            = var.system_node_pool.min_count
    max_count            = var.system_node_pool.max_count
    os_disk_size_gb      = var.system_node_pool.os_disk_size_gb
    os_disk_type         = var.system_node_pool.os_disk_type
    vnet_subnet_id       = local.effective_subnet_id
    zones                = length(var.system_node_pool.zones) > 0 ? var.system_node_pool.zones : null
    tags                 = local.resource_tags

    node_labels = {
      "sie.superlinked.com/node-type" = "cpu"
    }

    upgrade_settings {
      max_surge = "10%"
    }
  }

  # Identity — UserAssigned for cluster, separate identity for kubelet
  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  kubelet_identity {
    client_id                 = azurerm_user_assigned_identity.kubelet.client_id
    object_id                 = azurerm_user_assigned_identity.kubelet.principal_id
    user_assigned_identity_id = azurerm_user_assigned_identity.kubelet.id
  }

  # Network profile — Azure CNI Overlay by default
  network_profile {
    network_plugin      = var.network_plugin
    network_plugin_mode = var.network_plugin_mode
    network_policy      = var.network_policy
    service_cidr        = var.service_cidr
    dns_service_ip      = var.dns_service_ip
    outbound_type       = "loadBalancer"
    pod_cidr            = var.network_plugin_mode == "overlay" ? var.pod_cidr : null
  }

  # Private cluster
  private_cluster_enabled             = var.private_cluster_enabled
  private_cluster_public_fqdn_enabled = var.private_cluster_enabled

  # API server authorized IP ranges
  dynamic "api_server_access_profile" {
    for_each = length(var.authorized_ip_ranges) > 0 ? [1] : []
    content {
      authorized_ip_ranges = var.authorized_ip_ranges
    }
  }

  # Workload Identity + OIDC issuer
  oidc_issuer_enabled       = var.enable_workload_identity
  workload_identity_enabled = var.enable_workload_identity

  # Cluster-wide autoscaler profile
  auto_scaler_profile {
    scale_down_delay_after_add    = "10m"
    scale_down_unneeded           = "10m"
    skip_nodes_with_local_storage = false
    max_graceful_termination_sec  = 600
  }

  tags = local.resource_tags

  lifecycle {
    ignore_changes = [
      default_node_pool[0].node_count
    ]
  }

  depends_on = [
    azurerm_role_assignment.aks_mi_operator,
    azurerm_role_assignment.aks_network_contributor,
  ]
}

# =============================================================================
# Ingress Public IP
# =============================================================================
# Static IP owned by your resource group (not the AKS-managed MC_ group).
# Survives cluster destroy/recreate — point DNS here once and forget.
# Pass to ingress-nginx via:
#   --set controller.service.loadBalancerIP=$(terraform output -raw ingress_public_ip)
#   --set controller.service.annotations."service\.beta\.kubernetes\.io/azure-load-balancer-resource-group"=$(terraform output -raw resource_group_name)

resource "azurerm_public_ip" "ingress" {
  count = var.create_ingress_public_ip ? 1 : 0

  name                = "${var.cluster_name}-ingress-pip"
  location            = local.rg_location
  resource_group_name = local.rg_name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.resource_tags
}

# AKS cluster identity needs Network Contributor on the ingress IP
# so the load balancer controller can attach it to the LB frontend.
resource "azurerm_role_assignment" "aks_ingress_ip" {
  count = var.create_ingress_public_ip ? 1 : 0

  scope                = azurerm_public_ip.ingress[0].id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

# =============================================================================
# Deletion Protection (Management Lock)
# =============================================================================

resource "azurerm_management_lock" "aks" {
  count = var.deletion_protection ? 1 : 0

  name       = "${var.cluster_name}-delete-lock"
  scope      = azurerm_kubernetes_cluster.primary.id
  lock_level = "CanNotDelete"
  notes      = "Deletion protection for SIE AKS cluster. Set deletion_protection=false to remove."
}
