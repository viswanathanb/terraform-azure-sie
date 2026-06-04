# SIE AKS Terraform - Validation Tests
#
# Run with: terraform test
# Requires Terraform >= 1.7.0

provider "azurerm" {
  features {}
}

# =============================================================================
# Variable Validation Tests (plan-only, no infrastructure)
# =============================================================================

run "validate_cluster_name" {
  command = plan

  variables {
    location     = "eastus"
    cluster_name = "sie-test"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.primary.name == "sie-test"
    error_message = "Cluster name should match input variable"
  }
}

run "validate_resource_group_name" {
  command = plan

  variables {
    location     = "eastus"
    cluster_name = "sie-test"
  }

  assert {
    condition     = azurerm_resource_group.main[0].name == "sie-test-rg"
    error_message = "Resource group name should default to {cluster_name}-rg"
  }
}

run "validate_gpu_node_pool_config" {
  command = plan

  variables {
    location     = "eastus"
    cluster_name = "sie-test"
    gpu_node_pools = [
      {
        name      = "a10pool"
        vm_size   = "Standard_NV36ads_A10_v5"
        min_count = 0
        max_count = 10
        priority  = "Spot"
        zones     = []
        labels    = {}
        taints    = []
      }
    ]
  }

  assert {
    condition     = azurerm_kubernetes_cluster_node_pool.gpu["a10pool"].vm_size == "Standard_NV36ads_A10_v5"
    error_message = "GPU VM size should match"
  }

  assert {
    condition     = azurerm_kubernetes_cluster_node_pool.gpu["a10pool"].priority == "Spot"
    error_message = "Priority should be Spot"
  }
}

run "validate_workload_identity_enabled" {
  command = plan

  variables {
    location                 = "eastus"
    cluster_name             = "sie-test"
    enable_workload_identity = true
  }

  assert {
    condition     = azurerm_kubernetes_cluster.primary.oidc_issuer_enabled == true
    error_message = "OIDC issuer should be enabled when workload identity is on"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.primary.workload_identity_enabled == true
    error_message = "Workload identity should be enabled"
  }
}

run "validate_private_cluster_config" {
  command = plan

  variables {
    location                = "eastus"
    cluster_name            = "sie-test"
    create_network          = true
    private_cluster_enabled = true
  }

  assert {
    condition     = azurerm_kubernetes_cluster.primary.private_cluster_enabled == true
    error_message = "Private cluster should be enabled"
  }
}

# =============================================================================
# Security Validation Tests
# =============================================================================

run "validate_identity_role_assignments" {
  command = plan

  variables {
    location     = "eastus"
    cluster_name = "sie-test"
  }

  assert {
    condition     = azurerm_role_assignment.aks_mi_operator.role_definition_name == "Managed Identity Operator"
    error_message = "AKS identity should have Managed Identity Operator role"
  }
}

run "validate_acr_pull_role" {
  command = plan

  variables {
    location                  = "eastus"
    cluster_name              = "sie-test"
    create_container_registry = true
  }

  assert {
    condition     = azurerm_role_assignment.kubelet_acr_pull[0].role_definition_name == "AcrPull"
    error_message = "Kubelet identity should have AcrPull role on ACR"
  }
}
