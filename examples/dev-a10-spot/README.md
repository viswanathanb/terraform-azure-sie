# Development Cluster with A10 Spot GPUs

Creates a minimal AKS cluster with a single A10 GPU spot node pool — ideal for development and testing SIE (Search Inference Engine) workloads at low cost.

## What this example creates

| Resource | Configuration |
|----------|---------------|
| Resource group | `{cluster_name}-rg` in your chosen region |
| AKS cluster | Private API disabled (dev), Workload Identity, CNI Overlay |
| GPU node pool | 1x NVIDIA A10 per node (Standard_NV36ads_A10_v5), spot VMs, scale 0-5 |
| System node pool | Standard_D4s_v5, scale 1-3 (system workloads) |
| Container Registry | Standard SKU for SIE images |

**Estimated cost**: ~$0.64/hr spot (~$3.20/hr on-demand) when a GPU node is running. $0/hr when scaled to zero.

## Usage

```bash
export TF_VAR_location="eastus"

terraform init
terraform plan
terraform apply
```

After apply, deploy SIE via Helm:

```bash
# Configure kubectl
$(terraform output -raw kubectl_command)

# Install SIE (gateway, workers, KEDA, Prometheus, Grafana)
helm upgrade --install sie-cluster oci://ghcr.io/superlinked/charts/sie-cluster \
  --create-namespace -n sie \
  --set serviceAccount.annotations."azure\.workload\.identity/client-id"="$(terraform output -raw sie_workload_identity_client_id)"
```

## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `location` | `eastus` | Azure region |
| `cluster_name` | `sie-dev` | Cluster name |
| `create_container_registry` | `true` | Create an ACR for SIE images |

## Outputs

| Output | Description |
|--------|-------------|
| `cluster_name` | AKS cluster name |
| `kubectl_command` | Run this to configure kubectl |
| `acr_login_server` | ACR login server for pushing images |
| `acr_server_repository_url` | Push target for `sie-server` images |
| `acr_gateway_repository_url` | Push target for `sie-gateway` images |
| `acr_config_repository_url` | Push target for `sie-config` images |
| `sie_workload_identity_client_id` | Client ID for Helm service account annotation |
| `workload_identity_annotation` | Full annotation for K8s service account |
| `resource_group_name` | Azure resource group name |

## Customizing

**Change region:**

```bash
export TF_VAR_location="westeurope"
```

**Use on-demand instead of spot (more reliable, higher cost):**

Override `gpu_node_pools` in a `terraform.tfvars` file:

```hcl
gpu_node_pools = [
  {
    name      = "a10-ondemand"
    vm_size   = "Standard_NV36ads_A10_v5"
    min_count = 0
    max_count = 5
    priority  = "Regular"
  }
]
```

**Use T4 instead (budget option, 16GB VRAM):**

```hcl
gpu_node_pools = [
  {
    name      = "t4-spot"
    vm_size   = "Standard_NC4as_T4_v3"
    min_count = 0
    max_count = 5
    priority  = "Spot"
    taints = [{
      key    = "nvidia.com/gpu"
      value  = "present"
      effect = "NoSchedule"
    }]
    labels = {
      "sie.superlinked.com/gpu-type" = "t4"
    }
  }
]
```

## Prerequisites

1. Azure subscription with billing enabled
2. GPU quota for NV-series in your region (check: `az vm list-skus --location eastus --resource-type virtualMachines --query "[?contains(name,'NV36')]"`)
3. `Microsoft.ContainerService` provider registered: `az provider register --namespace Microsoft.ContainerService`

## Cleanup

```bash
terraform destroy
```
