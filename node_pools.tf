# SIE AKS Cluster - GPU Node Pools
#
# Manages GPU user node pools for the cluster.
# GPU pools use Spot VMs by default for cost savings.
#
# The system (CPU) node pool is defined inline in the AKS cluster resource
# (main.tf default_node_pool) because AKS requires it.

# =============================================================================
# GPU Node Pools
# =============================================================================

resource "azurerm_kubernetes_cluster_node_pool" "gpu" {
  for_each = { for pool in var.gpu_node_pools : pool.name => pool }

  name                  = each.value.name
  kubernetes_cluster_id = azurerm_kubernetes_cluster.primary.id
  vm_size               = each.value.vm_size
  auto_scaling_enabled  = true
  min_count             = each.value.min_count
  max_count             = each.value.max_count
  os_disk_size_gb       = each.value.os_disk_size_gb
  os_disk_type          = each.value.os_disk_type
  os_type               = "Linux"
  priority              = each.value.priority
  eviction_policy       = each.value.priority == "Spot" ? each.value.eviction_policy : null
  spot_max_price        = each.value.priority == "Spot" ? each.value.spot_max_price : null
  vnet_subnet_id        = local.effective_subnet_id
  zones                 = length(each.value.zones) > 0 ? each.value.zones : null

  # AKS auto-installs NVIDIA drivers on N-series VMs.
  # Explicit "Install" prevents force-replacement drift on re-apply.
  gpu_driver = "Install"

  node_labels = merge(each.value.labels, {
    "sie.superlinked.com/node-type" = "gpu"
  })

  node_taints = [for t in each.value.taints : "${t.key}=${t.value}:${t.effect}"]

  tags = local.resource_tags

  lifecycle {
    ignore_changes = [
      node_count,
      node_labels["kubernetes.azure.com/scalesetpriority"],
      node_taints,
    ]
  }
}
