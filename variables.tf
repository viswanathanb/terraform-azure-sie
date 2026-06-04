# SIE AKS Cluster - Infrastructure Variables
#
# Variables for Azure-only resources (no K8s/Helm configuration).

# =============================================================================
# Required Variables
# =============================================================================

variable "location" {
  description = "Azure region for the cluster (e.g., eastus, westeurope, swedencentral)"
  type        = string
  default     = "eastus"
}

variable "cluster_name" {
  description = "Name of the AKS cluster"
  type        = string
  default     = "sie-cluster"
}

variable "resource_group_name" {
  description = "Name for the Azure resource group. If empty, defaults to {cluster_name}-rg."
  type        = string
  default     = ""
}

variable "create_resource_group" {
  description = "Create the Azure resource group (set false to use existing)"
  type        = bool
  default     = true
}

variable "deletion_protection" {
  description = "Enable deletion protection via management lock (set to false for dev/test)"
  type        = bool
  default     = true
}

# =============================================================================
# Network Configuration
# =============================================================================

variable "create_network" {
  description = "Create VNet and subnet (set false to use existing)"
  type        = bool
  default     = true
}

variable "vnet_name" {
  description = "VNet name (created if create_network=true)"
  type        = string
  default     = "sie-vnet"
}

variable "subnet_name" {
  description = "Subnet name (created if create_network=true)"
  type        = string
  default     = "sie-subnet"
}

variable "vnet_address_space" {
  description = "Address space for the VNet"
  type        = string
  default     = "10.0.0.0/16"
}

variable "subnet_cidr" {
  description = "CIDR range for the AKS subnet"
  type        = string
  default     = "10.0.0.0/20"
}

variable "subnet_id" {
  description = "Existing subnet resource ID (required when create_network=false)"
  type        = string
  default     = ""
}

variable "pod_cidr" {
  description = "CIDR range for pods (used with overlay networking)"
  type        = string
  default     = "10.244.0.0/16"
}

variable "service_cidr" {
  description = "CIDR range for Kubernetes services"
  type        = string
  default     = "10.2.0.0/16"
}

variable "dns_service_ip" {
  description = "IP address for the Kubernetes DNS service (must be within service_cidr)"
  type        = string
  default     = "10.2.0.10"
}

# =============================================================================
# Cluster Configuration
# =============================================================================

variable "kubernetes_version" {
  description = "Kubernetes version (null = latest available)"
  type        = string
  default     = null
}

variable "automatic_upgrade_channel" {
  description = "AKS automatic upgrade channel: patch, rapid, stable, node-image, or none"
  type        = string
  default     = "stable"
}

variable "sku_tier" {
  description = "AKS SKU tier: Free or Standard (Standard includes uptime SLA)"
  type        = string
  default     = "Free"
}

variable "private_cluster_enabled" {
  description = "Enable private cluster (API server on private endpoint)"
  type        = bool
  default     = true
}

variable "authorized_ip_ranges" {
  description = "CIDR blocks authorized to access the Kubernetes API server"
  type        = list(string)
  default     = []
}

variable "network_plugin" {
  description = "AKS network plugin: azure"
  type        = string
  default     = "azure"
}

variable "network_plugin_mode" {
  description = "AKS network plugin mode: overlay (recommended) or null for standard CNI"
  type        = string
  default     = "overlay"
}

variable "network_policy" {
  description = "AKS network policy: calico, azure, or null"
  type        = string
  default     = "calico"
}

# =============================================================================
# System Node Pool (default AKS node pool for system workloads)
# =============================================================================

variable "system_node_pool" {
  description = "System node pool for AKS system workloads (kube-system, coredns, etc.)"
  type = object({
    vm_size         = string
    min_count       = number
    max_count       = number
    os_disk_size_gb = optional(number, 50)
    os_disk_type    = optional(string, "Managed")
    zones           = optional(list(string), [])
  })
  default = {
    vm_size   = "Standard_D4s_v5"
    min_count = 1
    max_count = 5
  }
}

# =============================================================================
# GPU Node Pools
# =============================================================================

variable "gpu_node_pools" {
  description = "GPU node pool configurations"
  type = list(object({
    name            = string
    vm_size         = string # e.g., Standard_NC4as_T4_v3, Standard_NV36ads_A10_v5, Standard_NC24ads_A100_v4
    min_count       = number
    max_count       = number
    os_disk_size_gb = optional(number, 128)
    os_disk_type    = optional(string, "Ephemeral")
    priority        = optional(string, "Regular") # Regular or Spot
    eviction_policy = optional(string, "Delete")  # Delete or Deallocate (Spot only)
    spot_max_price  = optional(number, -1)        # -1 = pay up to on-demand price
    zones           = optional(list(string), [])
    taints = optional(list(object({
      key    = string
      value  = string
      effect = string # NoSchedule, PreferNoSchedule, NoExecute
    })), [])
    labels = optional(map(string), {})
  }))
  default = [
    {
      name      = "a10pool"
      vm_size   = "Standard_NV36ads_A10_v5" # 36 vCPU, 440GB RAM, 1x A10 (24GB VRAM)
      min_count = 1
      max_count = 10
      priority  = "Spot"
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

  validation {
    condition = alltrue([
      for pool in var.gpu_node_pools :
      can(regex("^[a-z][a-z0-9]{0,11}$", pool.name))
    ])
    error_message = "AKS node pool names must be lowercase alphanumeric, start with a letter, and be 1-12 characters."
  }
}

# =============================================================================
# Workload Identity
# =============================================================================

variable "enable_workload_identity" {
  description = "Enable Workload Identity for Azure Blob Storage access"
  type        = bool
  default     = true
}

variable "sie_service_account_name" {
  description = "Name of the K8s service account for SIE workloads"
  type        = string
  default     = "sie-server"
}

variable "sie_namespace" {
  description = "Kubernetes namespace for SIE workloads"
  type        = string
  default     = "sie"
}

variable "storage_account_id" {
  description = <<-EOT
    Resource ID of a pre-existing Azure Storage account to grant the SIE
    workload identity read access. Use this for BYO-storage deployments.
    Leave empty and set `create_model_cache = true` to have the module
    provision a managed storage account (recommended for new clusters).
  EOT
  type        = string
  default     = ""
}

# =============================================================================
# Model cache + payload store
#
# When `create_model_cache = true` the module provisions a storage account
# with two blob containers that serve co-tenant workloads:
#
#   <account>/models/...    Model weights, populated by `sie-admin cache
#                           populate` and read by SIE workers at startup.
#
#   <account>/payloads/...  Large work-item payloads (images, long
#                           documents) that exceed the in-band 1MiB
#                           NATS message budget.
#
# Two built-in Azure roles scoped to their respective containers:
#   Storage Blob Data Reader      on  models    container
#   Storage Blob Data Contributor on  payloads  container
# =============================================================================

variable "create_model_cache" {
  description = <<-EOT
    Create a managed storage account with `models` and `payloads` blob
    containers. When true, the module also creates container-scoped role
    assignments for the SIE workload identity. Leave false (default) and
    set `storage_account_id` to keep BYO-storage behavior.
  EOT
  type        = bool
  default     = false
}

variable "model_cache_location" {
  description = <<-EOT
    Location for the managed model-cache storage account. Defaults to
    the cluster location for lowest latency. Only used when
    `create_model_cache = true`.
  EOT
  type        = string
  default     = ""
}

variable "model_cache_account_tier" {
  description = "Storage account tier: Standard or Premium. Only used when create_model_cache=true."
  type        = string
  default     = "Standard"
}

variable "model_cache_replication_type" {
  description = "Storage account replication type: LRS, GRS, ZRS, etc. Only used when create_model_cache=true."
  type        = string
  default     = "LRS"
}

variable "model_cache_versioning_enabled" {
  description = "Enable blob versioning on the managed model-cache storage account. Only used when create_model_cache=true."
  type        = bool
  default     = false
}

variable "model_cache_payload_expiration_days" {
  description = <<-EOT
    Lifecycle expiration (in days) for blobs in the `payloads` container.
    The runtime TTL on the gateway is the primary GC mechanism (default
    300s); this lifecycle rule is the long-tail safety net for orphans.
    Only used when `create_model_cache = true`.
  EOT
  type        = number
  default     = 1
}

# =============================================================================
# Ingress
# =============================================================================

variable "create_ingress_public_ip" {
  description = <<-EOT
    Create a static public IP for the ingress controller. When true, the IP
    is owned by your resource group (not the AKS-managed MC_ group), so it
    survives cluster destroy/recreate cycles and can be pre-pointed in DNS.
    Pass the IP to the ingress-nginx Helm chart via the `ingress_public_ip`
    output.
  EOT
  type        = bool
  default     = true
}

# =============================================================================
# Container Registry
# =============================================================================

variable "create_container_registry" {
  description = "Create Azure Container Registry for SIE images"
  type        = bool
  default     = true
}

variable "acr_sku" {
  description = "ACR SKU: Basic, Standard, or Premium (Premium required for retention policies)"
  type        = string
  default     = "Standard"
}

# =============================================================================
# Tags
# =============================================================================

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default = {
    "managed-by" = "terraform"
    "app"        = "sie"
  }
}
