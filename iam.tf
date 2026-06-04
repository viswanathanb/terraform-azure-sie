# SIE AKS Cluster - IAM Configuration
#
# Managed identities and role assignments for AKS nodes and SIE workloads.

# =============================================================================
# Managed Identities
# =============================================================================

# Cluster identity (control plane operations)
resource "azurerm_user_assigned_identity" "aks" {
  name                = local.names.identity_cluster
  location            = local.rg_location
  resource_group_name = local.rg_name
  tags                = local.resource_tags
}

# Kubelet identity (node-level operations: pull images, etc.)
resource "azurerm_user_assigned_identity" "kubelet" {
  name                = local.names.identity_nodes
  location            = local.rg_location
  resource_group_name = local.rg_name
  tags                = local.resource_tags
}

# =============================================================================
# Cluster Identity Role Assignments
# =============================================================================

# AKS cluster identity needs Managed Identity Operator on the kubelet identity
resource "azurerm_role_assignment" "aks_mi_operator" {
  scope                = azurerm_user_assigned_identity.kubelet.id
  role_definition_name = "Managed Identity Operator"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

# AKS cluster identity needs Network Contributor on the subnet for CNI
resource "azurerm_role_assignment" "aks_network_contributor" {
  count = var.create_network ? 1 : 0

  scope                = azurerm_subnet.aks[0].id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

# Kubelet identity needs AcrPull on the container registry
resource "azurerm_role_assignment" "kubelet_acr_pull" {
  count = var.create_container_registry ? 1 : 0

  scope                = azurerm_container_registry.sie[0].id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.kubelet.principal_id
}

# =============================================================================
# Workload Identity for SIE
# =============================================================================

# Azure managed identity for SIE workloads (Blob Storage access)
resource "azurerm_user_assigned_identity" "sie_workload" {
  count = var.enable_workload_identity ? 1 : 0

  name                = local.names.identity_workload
  location            = local.rg_location
  resource_group_name = local.rg_name
  tags                = local.resource_tags
}

# Wait for the OIDC issuer to propagate after AKS cluster creation.
# Without this, the federated identity credential may fail on first apply.
resource "time_sleep" "wait_for_oidc_issuer" {
  count = var.enable_workload_identity ? 1 : 0

  depends_on      = [azurerm_kubernetes_cluster.primary]
  create_duration = "30s"

  triggers = {
    cluster_id = azurerm_kubernetes_cluster.primary.id
  }
}

# Federated identity credential — allows the K8s service account to
# authenticate as the Azure managed identity via OIDC token exchange.
resource "azurerm_federated_identity_credential" "sie_workload" {
  count = var.enable_workload_identity ? 1 : 0

  name                      = "sie-workload-federated"
  user_assigned_identity_id = azurerm_user_assigned_identity.sie_workload[0].id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = azurerm_kubernetes_cluster.primary.oidc_issuer_url
  subject                   = "system:serviceaccount:${var.sie_namespace}:${var.sie_service_account_name}"

  depends_on = [
    azurerm_kubernetes_cluster.primary,
    time_sleep.wait_for_oidc_issuer,
  ]
}

# =============================================================================
# BYO Storage Account Access
# =============================================================================

# Grant workload identity read access to an existing storage account.
# Retained for BYO-storage deployments. New clusters should use the managed
# model cache (create_model_cache = true) for tighter container-scoped roles.
resource "azurerm_role_assignment" "sie_storage_blob_reader" {
  count = var.enable_workload_identity && var.storage_account_id != "" ? 1 : 0

  scope                = var.storage_account_id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = azurerm_user_assigned_identity.sie_workload[0].principal_id
}

# =============================================================================
# Managed Model Cache — Container-Scoped Role Assignments
#
# Two built-in Azure roles scoped to individual blob containers achieve the
# same least-privilege separation as GCP's prefix-scoped custom IAM roles:
#   - Storage Blob Data Reader      on  models/    container
#   - Storage Blob Data Contributor  on  payloads/  container
#
# Workers can read model weights but cannot delete or overwrite them.
# The gateway can write and delete payload refs but cannot touch weights.
# =============================================================================

resource "azurerm_role_assignment" "sie_model_reader" {
  count = var.create_model_cache && var.enable_workload_identity ? 1 : 0

  scope                = azurerm_storage_container.models[0].resource_manager_id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = azurerm_user_assigned_identity.sie_workload[0].principal_id
}

resource "azurerm_role_assignment" "sie_payload_writer" {
  count = var.create_model_cache && var.enable_workload_identity ? 1 : 0

  scope                = azurerm_storage_container.payloads[0].resource_manager_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.sie_workload[0].principal_id
}
