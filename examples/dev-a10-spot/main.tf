# SIE AKS Cluster - Development Example (A10 Spot)
#
# Creates an AKS cluster with GPU nodes. K8s resources (KEDA, Prometheus,
# SIE application) are deployed via Helm after this terraform apply.
#
# See oci://ghcr.io/superlinked/charts/sie-cluster for the Helm chart.
#
# Features:
#   - 1x A10 GPU spot pool (scale 0-5, 24GB VRAM — closest to GCP L4)
#   - Workload Identity for Azure Blob Storage access
#   - Azure Container Registry for SIE images
#
# Prerequisites:
#   1. Azure subscription with billing enabled
#   2. GPU quota (check: az vm list-skus --location LOCATION --resource-type virtualMachines --query "[?contains(name,'NV')]")
#   3. Microsoft.ContainerService provider registered
#
# Usage:
#   export TF_VAR_location="eastus"
#   terraform init
#   terraform plan
#   terraform apply
#
# After apply, deploy K8s resources (batteries-included Helm chart):
#   $(terraform output -raw kubectl_command)
#   helm upgrade --install sie-cluster oci://ghcr.io/superlinked/charts/sie-cluster \
#     --create-namespace -n sie \
#     --set serviceAccount.annotations."azure\.workload\.identity/client-id"="$(terraform output -raw sie_workload_identity_client_id)"
#
# Cleanup:
#   helm uninstall sie-cluster -n sie
#   terraform destroy

terraform {
  required_version = ">= 1.14"

  # Local backend (state stored on disk)
  # Uncomment to use Azure Storage backend:
  # backend "azurerm" {
  #   resource_group_name  = "your-tfstate-rg"
  #   storage_account_name = "yourtfstateaccount"
  #   container_name       = "tfstate"
  #   key                  = "sie/aks.tfstate"
  # }
}

provider "azurerm" {
  features {}
}

# =============================================================================
# Variables
# =============================================================================

variable "location" {
  description = "Azure region"
  type        = string
  default     = "eastus"
}

variable "cluster_name" {
  description = "AKS cluster name"
  type        = string
  default     = "sie-dev"
}

variable "create_container_registry" {
  description = "Whether to create an Azure Container Registry for SIE images"
  type        = bool
  default     = true
}

# =============================================================================
# SIE AKS Infra Module
# =============================================================================

module "infra" {
  source = "../../"

  location            = var.location
  cluster_name        = var.cluster_name
  deletion_protection = false # Dev cluster — allow easy cleanup

  # Network
  create_network          = true
  private_cluster_enabled = false # Dev — keep API server public for easy access

  # System node pool
  system_node_pool = {
    vm_size   = "Standard_D4s_v5" # 4 vCPU, 16 GB RAM
    min_count = 1
    max_count = 3
  }

  # GPU node pool — A10 for inference (24GB VRAM, closest to GCP L4)
  gpu_node_pools = [
    {
      name      = "a10spot"
      vm_size   = "Standard_NV36ads_A10_v5" # 36 vCPU, 440 GB RAM, 1x A10
      min_count = 0                         # Scale to zero when idle
      max_count = 5
      priority  = "Spot"
      zones     = ["1", "2", "3"]
      taints = [{
        key    = "nvidia.com/gpu"
        value  = "present"
        effect = "NoSchedule"
      }]
      labels = {
        "sie.superlinked.com/gpu-type" = "a10"
      }
    }
  ]

  # Workload Identity for Blob Storage access
  enable_workload_identity = true
  sie_namespace            = "sie"
  sie_service_account_name = "sie-server"

  # Container Registry
  create_container_registry = var.create_container_registry

  tags = {
    "environment"               = "dev"
    "managed-by"                = "terraform"
    "informationclassification" = "i3"
  }
}

# =============================================================================
# Outputs
# =============================================================================

output "cluster_name" {
  description = "AKS cluster name"
  value       = module.infra.cluster_name
}

output "kubectl_command" {
  description = "Command to configure kubectl"
  value       = module.infra.kubectl_config_command
}

output "acr_login_server" {
  description = "ACR login server for pushing images"
  value       = module.infra.acr_login_server
}

output "acr_server_repository_url" {
  description = "ACR image repository URL for sie-server images"
  value       = module.infra.acr_server_repository_url
}

output "acr_gateway_repository_url" {
  description = "ACR image repository URL for sie-gateway images"
  value       = module.infra.acr_gateway_repository_url
}

output "acr_config_repository_url" {
  description = "ACR image repository URL for sie-config images"
  value       = module.infra.acr_config_repository_url
}

output "sie_workload_identity_client_id" {
  description = "Client ID for Workload Identity (pass to Helm)"
  value       = module.infra.sie_workload_identity_client_id
}

output "workload_identity_annotation" {
  description = "Annotation for Kubernetes service accounts (Workload Identity)"
  value       = module.infra.workload_identity_client_id_annotation
}

output "resource_group_name" {
  description = "Azure resource group name"
  value       = module.infra.resource_group_name
}

output "ingress_public_ip" {
  description = "Static public IP for the ingress controller"
  value       = module.infra.ingress_public_ip
}

output "ingress_helm_args" {
  description = "Helm --set arguments for ingress-nginx with static IP"
  value       = module.infra.ingress_helm_args
}
