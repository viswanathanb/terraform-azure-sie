# SIE AKS Cluster - Infrastructure Outputs
#
# Outputs consumed by the sie-cluster Helm chart and external tooling.

# =============================================================================
# Cluster Connection
# =============================================================================

output "cluster_endpoint" {
  description = "AKS cluster API endpoint"
  value       = azurerm_kubernetes_cluster.primary.kube_config[0].host
  sensitive   = true
}

output "cluster_ca_certificate" {
  description = "AKS cluster CA certificate (base64 encoded)"
  value       = azurerm_kubernetes_cluster.primary.kube_config[0].cluster_ca_certificate
  sensitive   = true
}

output "cluster_name" {
  description = "AKS cluster name"
  value       = azurerm_kubernetes_cluster.primary.name
}

output "cluster_id" {
  description = "AKS cluster resource ID"
  value       = azurerm_kubernetes_cluster.primary.id
}

output "cluster_location" {
  description = "AKS cluster location (region)"
  value       = azurerm_kubernetes_cluster.primary.location
}

# =============================================================================
# Subscription and Location
# =============================================================================

output "resource_group_name" {
  description = "Azure resource group name"
  value       = local.rg_name
}

output "location" {
  description = "Azure region"
  value       = var.location
}

# =============================================================================
# Managed Identities
# =============================================================================

output "kubelet_identity_client_id" {
  description = "Client ID of the kubelet managed identity"
  value       = azurerm_user_assigned_identity.kubelet.client_id
}

output "kubelet_identity_object_id" {
  description = "Object ID of the kubelet managed identity (for additional role assignments)"
  value       = azurerm_user_assigned_identity.kubelet.principal_id
}

output "sie_workload_identity_client_id" {
  description = "Client ID of the SIE workload managed identity (Workload Identity)"
  value       = var.enable_workload_identity ? azurerm_user_assigned_identity.sie_workload[0].client_id : null
}

# =============================================================================
# Network Information
# =============================================================================

output "vnet_name" {
  description = "Virtual network name"
  value       = var.create_network ? azurerm_virtual_network.main[0].name : null
}

output "subnet_name" {
  description = "Subnet name"
  value       = var.create_network ? azurerm_subnet.aks[0].name : null
}

# =============================================================================
# Model Cache and Payload Store (managed storage)
#
# Populated only when `create_model_cache = true`. The `model_cache_helm_args`
# output is the recommended way to pass these values to Helm.
# =============================================================================

output "model_cache_storage_account_name" {
  description = "Name of the managed model-cache storage account. Null when create_model_cache=false."
  value       = local.managed_model_cache_account
}

output "model_cache_blob_url" {
  description = <<-EOT
    Azure Blob Storage URL of the managed model-cache including the
    `models` container. Pass to Helm as `workers.common.clusterCache.url`.
    Null when `create_model_cache=false`.
  EOT
  value = (
    var.create_model_cache
    ? "https://${azurerm_storage_account.model_cache[0].name}.blob.core.windows.net/models"
    : null
  )
}

output "payload_store_blob_url" {
  description = <<-EOT
    Azure Blob Storage URL of the gateway payload store (`payloads`
    container). The Helm chart auto-derives this from
    `workers.common.clusterCache.url`. Null when `create_model_cache=false`.
  EOT
  value = (
    var.create_model_cache
    ? "https://${azurerm_storage_account.model_cache[0].name}.blob.core.windows.net/payloads"
    : null
  )
}

output "model_cache_helm_args" {
  description = <<-EOT
    Helm --set arguments to wire the managed model-cache storage into the
    sie-cluster chart. Empty when `create_model_cache=false`.
  EOT
  value = (
    var.create_model_cache
    ? join(" ", [
      "--set workers.common.clusterCache.enabled=true",
      "--set workers.common.clusterCache.url=https://${azurerm_storage_account.model_cache[0].name}.blob.core.windows.net/models",
    ])
    : ""
  )
}

# =============================================================================
# Container Registry
# =============================================================================

output "acr_login_server" {
  description = "ACR login server URL for SIE images"
  value       = local.acr_login_server
}

output "acr_server_repository_url" {
  description = "ACR image repository URL for sie-server images"
  value       = local.acr_server_repository_url
}

output "acr_gateway_repository_url" {
  description = "ACR image repository URL for sie-gateway images"
  value       = local.acr_gateway_repository_url
}

output "acr_config_repository_url" {
  description = "ACR image repository URL for sie-config images"
  value       = local.acr_config_repository_url
}

# =============================================================================
# Node Pools
# =============================================================================

output "system_node_pool_name" {
  description = "System node pool name"
  value       = "system"
}

output "gpu_node_pool_names" {
  description = "GPU node pool names"
  value       = [for pool in azurerm_kubernetes_cluster_node_pool.gpu : pool.name]
}

output "gpu_node_pools" {
  description = "GPU node pool configurations (for Helm chart worker pool configuration)"
  value       = var.gpu_node_pools
}

# =============================================================================
# kubectl Configuration
# =============================================================================

output "kubectl_config_command" {
  description = "Command to configure kubectl for this cluster"
  value       = "az aks get-credentials --resource-group ${local.rg_name} --name ${azurerm_kubernetes_cluster.primary.name}"
}

# =============================================================================
# Workload Identity Annotation
# =============================================================================

output "workload_identity_client_id_annotation" {
  description = "Annotation to add to K8s service account for Workload Identity"
  value       = var.enable_workload_identity ? "azure.workload.identity/client-id=${azurerm_user_assigned_identity.sie_workload[0].client_id}" : null
}

# =============================================================================
# Ingress Public IP
# =============================================================================

output "ingress_public_ip" {
  description = "Static public IP for the ingress controller. Null when create_ingress_public_ip=false."
  value       = var.create_ingress_public_ip ? azurerm_public_ip.ingress[0].ip_address : null
}

output "ingress_helm_args" {
  description = <<-EOT
    Helm --set arguments to wire the static ingress IP into ingress-nginx.
    Empty when create_ingress_public_ip=false.
  EOT
  value = (
    var.create_ingress_public_ip
    ? join(" ", [
      "--set controller.service.loadBalancerIP=${azurerm_public_ip.ingress[0].ip_address}",
      "--set controller.service.annotations.\"service\\.beta\\.kubernetes\\.io/azure-load-balancer-resource-group\"=${local.rg_name}",
    ])
    : ""
  )
}

# =============================================================================
# OIDC Issuer
# =============================================================================

output "oidc_issuer_url" {
  description = "OIDC issuer URL (for external federated identity setup)"
  value       = var.enable_workload_identity ? azurerm_kubernetes_cluster.primary.oidc_issuer_url : null
}

# =============================================================================
# Kubernetes Connection Details (for external providers)
# =============================================================================

output "kubernetes_host" {
  description = "Kubernetes API server host"
  value       = azurerm_kubernetes_cluster.primary.kube_config[0].host
  sensitive   = true
}

# =============================================================================
# Terraform-to-Helm Contract
# =============================================================================
#
# The sie-cluster Helm chart depends on the following infra outputs.
# Pass them as Helm values after `terraform output`:
#
#   cluster_name                     -> informational
#   resource_group_name              -> .global.azure.resourceGroup
#   location                         -> .global.azure.location
#   sie_workload_identity_client_id  -> .serviceAccount.annotations
#                                       (azure.workload.identity/client-id)
#   workload_identity_client_id_annotation -> direct annotation value
#   acr_login_server                 -> image registry base URL
#   acr_*_repository_url             -> per-image repository URLs
#   gpu_node_pools                   -> .workers[*].nodeSelector / tolerations
#   kubectl_config_command           -> run before `helm install`
#
# Typical deploy sequence after `terraform apply`:
#   $(terraform output -raw kubectl_config_command)
#   helm upgrade --install sie-cluster deploy/helm/sie-cluster \
#     --set global.workloadIdentityAnnotation="$(terraform output -raw workload_identity_client_id_annotation)" \
#     --set global.acrLoginServer="$(terraform output -raw acr_login_server)"
