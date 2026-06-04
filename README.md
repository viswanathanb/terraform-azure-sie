# SIE AKS Terraform Module

One command to get a GPU-ready AKS cluster for [SIE](https://github.com/superlinked/sie) (Search Inference Engine). The module creates the underlying Azure resources (Resource Group, VNet, AKS, GPU node pools, ACR, Managed Identities, optional model-cache Blob Storage); the SIE application itself — gateway, sie-config, workers, KEDA, Prometheus, Grafana, Loki, NATS — is deployed on top via the [sie-cluster Helm chart](https://github.com/superlinked/sie).

- GPU node pools sized for scale-to-zero via KEDA (configured in the Helm chart)
- Azure Container Registry for SIE images
- Workload Identity for Azure Blob Storage access

## What you get

- **AKS cluster** with CNI Overlay networking and optional private API server
- **GPU node pools** — A10, T4, A100, or H100, with automatic NVIDIA driver installation
- **Scale-to-zero** — GPU nodes scale down to zero when idle, so you only pay when running inference
- **Azure Container Registry** — private Docker registry for SIE images
- **Workload Identity** — pods authenticate to Azure via federated OIDC, no service principal keys
- **Paired with the sie-cluster Helm chart** — Kubernetes workloads (gateway, sie-config, workers, NATS, ingress, auth) are installed on top of this cluster via Helm

## Module structure

| Layer | Path | What it creates |
|-------|------|-----------------|
| **Infrastructure** | this module | Azure resources only: Resource Group, VNet, AKS cluster, node pools, Managed Identities, ACR, optional model-cache Blob Storage. Can be applied without a running cluster. |
| **Application** | [sie-cluster Helm chart](https://github.com/superlinked/sie) | Kubernetes resources: sie-config, gateway, workers, NATS, KEDA, Prometheus, Grafana, Loki, optional ingress + oauth2-proxy. Applied after the cluster is up. |

## Quick start

```bash
cd examples/dev-a10-spot
export TF_VAR_location="eastus"
terraform init
terraform plan
terraform apply
```

After apply, configure kubectl, install the ingress controller, and deploy SIE:

```bash
# Point kubectl at the new cluster
$(terraform output -raw kubectl_command)

# Install ingress-nginx controller (uses static IP from Terraform)
helm upgrade --install ingress-nginx ingress-nginx \
  --repo https://kubernetes.github.io/ingress-nginx \
  --namespace ingress-nginx --create-namespace \
  $(terraform output -raw ingress_helm_args)

# Deploy SIE (gateway, workers, KEDA, Prometheus, Grafana)
helm upgrade --install sie-cluster oci://ghcr.io/superlinked/charts/sie-cluster \
  -f values-aks.yaml \
  --create-namespace -n sie \
  --set serviceAccount.annotations."azure\.workload\.identity/client-id"="$(terraform output -raw sie_workload_identity_client_id)"
```

## Examples

| Example | GPU | Description |
|---------|-----|-------------|
| [`dev-a10-spot`](examples/dev-a10-spot/) | A10 (Standard_NV36ads_A10_v5) | Spot VMs, scale 0-5 nodes, minimal cost for development |

## Prerequisites

1. **Azure subscription** with billing enabled
2. **GPU quota** in your target region — check with: `az vm list-skus --location REGION --resource-type virtualMachines --query "[?contains(name,'NV')]"`. Request increases at [Quotas](https://portal.azure.com/#view/Microsoft_Azure_Capacity/QuotaMenuBlade).
3. **Provider registered**: `az provider register --namespace Microsoft.ContainerService`
4. **Terraform** >= 1.14
5. **Azure CLI** authenticated: `az login`

## Variables

### Required

| Variable | Description |
|----------|-------------|
| `location` | Azure region (e.g., `eastus`, `westeurope`, `swedencentral`) |

### Cluster

| Variable | Default | Description |
|----------|---------|-------------|
| `cluster_name` | `sie-cluster` | AKS cluster name |
| `resource_group_name` | `{cluster_name}-rg` | Resource group name |
| `create_resource_group` | `true` | Create the RG (set `false` to use existing) |
| `deletion_protection` | `true` | Management lock to prevent accidental deletion (set `false` for dev) |
| `kubernetes_version` | `null` (latest) | Pin Kubernetes version, or let AKS manage it |
| `automatic_upgrade_channel` | `stable` | `patch`, `rapid`, `stable`, `node-image`, or `none` |
| `sku_tier` | `Free` | `Free` or `Standard` (Standard includes uptime SLA) |

### GPU configuration

| Variable | Default | Description |
|----------|---------|-------------|
| `gpu_node_pools` | 1x A10 spot pool | List of GPU node pool configurations (see below) |
| `system_node_pool` | Standard_D4s_v5 | System pool for kube-system workloads |

Each entry in `gpu_node_pools` supports:

| Field | Required | Default | Description |
|-------|----------|---------|-------------|
| `name` | yes | -- | Pool name (e.g., `a10spot`) — alphanumeric, max 12 chars |
| `vm_size` | yes | -- | Azure VM size (includes GPU) |
| `min_count` | yes | -- | Minimum nodes (0 = scale-to-zero) |
| `max_count` | yes | -- | Maximum nodes |
| `priority` | no | `Regular` | `Regular` or `Spot` (Spot saves ~60-80%) |
| `eviction_policy` | no | `Delete` | `Delete` or `Deallocate` (Spot only) |
| `spot_max_price` | no | `-1` | Max price for Spot VMs (-1 = up to on-demand) |
| `os_disk_size_gb` | no | `128` | OS disk size |
| `os_disk_type` | no | `Ephemeral` | `Ephemeral` (faster) or `Managed` |
| `zones` | no | all | Restrict to specific availability zones |
| `taints` | no | `[]` | Kubernetes taints for GPU isolation |
| `labels` | no | `{}` | Additional node labels |

**GPU VM cheat sheet:**

| GPU | Azure VM Size | VRAM | GPUs | Approx. spot/hr | Best for |
|-----|---------------|------|------|------------------|----------|
| T4 | `Standard_NC4as_T4_v3` | 16 GB | 1 | ~$0.13 | Budget inference |
| T4 x4 | `Standard_NC64as_T4_v3` | 64 GB | 4 | ~$0.50 | Multi-GPU |
| A10 | `Standard_NV36ads_A10_v5` | 24 GB | 1 | ~$0.64 | L4 equivalent, dev/medium models |
| A100 40GB | `Standard_NC24ads_A100_v4` | 40 GB | 1 | ~$2.50 | Large models, production |
| A100 80GB | `Standard_ND96amsr_A100_v4` | 640 GB | 8 | ~$12 | Maximum scale |
| H100 | `Standard_ND96isr_H100_v5` | 640 GB | 8 | N/A | Frontier models |

### Network

| Variable | Default | Description |
|----------|---------|-------------|
| `create_network` | `true` | Create VNet and subnet (set `false` to use existing) |
| `vnet_name` | `sie-vnet` | VNet name |
| `subnet_name` | `sie-subnet` | Subnet name |
| `vnet_address_space` | `10.0.0.0/16` | VNet address space |
| `subnet_cidr` | `10.0.0.0/20` | Subnet CIDR |
| `subnet_id` | `""` | Existing subnet ID (when `create_network=false`) |
| `pod_cidr` | `10.244.0.0/16` | Pod CIDR (CNI Overlay) |
| `service_cidr` | `10.2.0.0/16` | Kubernetes service CIDR |
| `dns_service_ip` | `10.2.0.10` | DNS service IP (within `service_cidr`) |
| `private_cluster_enabled` | `true` | API server on private endpoint |
| `authorized_ip_ranges` | `[]` | CIDRs allowed to access the Kubernetes API |
| `network_plugin` | `azure` | Network plugin |
| `network_plugin_mode` | `overlay` | CNI Overlay (recommended) |
| `network_policy` | `calico` | Network policy engine |

### Application layer

This module only creates Azure resources (Resource Group, VNet, AKS, node pools, Managed Identities, ACR). The SIE application — gateway, sie-config, workers, observability stack, NATS, optional ingress + auth — is deployed separately via the [sie-cluster Helm chart](https://github.com/superlinked/sie).

### Observability

Azure Monitor (Log Analytics) and Managed Prometheus integration are planned for a future release.

## Outputs

After `terraform apply`, use these outputs to connect and deploy:

| Output | Description |
|--------|-------------|
| `kubectl_config_command` | Run this to configure kubectl |
| `cluster_name` | AKS cluster name |
| `cluster_endpoint` | AKS cluster API endpoint (sensitive) |
| `resource_group_name` | Azure resource group name |
| `acr_login_server` | ACR login server for pushing images |
| `acr_server_repository_url` | Push target for `sie-server` images |
| `acr_gateway_repository_url` | Push target for `sie-gateway` images |
| `acr_config_repository_url` | Push target for `sie-config` images |
| `sie_workload_identity_client_id` | Pass to Helm for Workload Identity |
| `workload_identity_client_id_annotation` | Direct annotation for K8s service account |
| `oidc_issuer_url` | OIDC issuer URL (for external federated identity) |
| `gpu_node_pools` | GPU pool configs (for Helm worker pool mapping) |

## Architecture

```
                      +----------------------------------------------------------+
                      |                 Azure Resource Group                     |
                      |                                                          |
+----------+          |  +----------------------------------------------------+  |
|          |  HTTPS   |  |           VNet (CNI Overlay networking)            |  |
|  Client  |--------> |  |                                                    |  |
|          |          |  |  +----------------------------------------------+  |  |
+----------+          |  |  |     AKS Cluster                              |  |  |
                      |  |  |                                              |  |  |
                      |  |  |  +------------+    +----------------------+  |  |  |
                      |  |  |  |   Gateway  |--->|    GPU Workers       |  |  |  |
                      |  |  |  |  (consumer)|    |  (A10 / A100 / T4)   |  |  |  |
                      |  |  |  +------+-----+    +----------------------+  |  |  |
                      |  |  |         |                    |               |  |  |
                      |  |  |  +------+-----+              |               |  |  |
                      |  |  |  | sie-config |  (writes + NATS deltas)      |  |  |
                      |  |  |  +------------+              |               |  |  |
                      |  |  |                              |               |  |  |
                      |  |  |  +--------------------------------------------+  |  |
                      |  |  |  |  KEDA . Prometheus . Grafana . Loki . NATS  |  |  |
                      |  |  |  +--------------------------------------------+  |  |
                      |  |  |                                              |  |  |
                      |  |  |  +--------------+  +----------------------+  |  |  |
                      |  |  |  | System Pool  |  |  GPU Pool(s)         |  |  |  |
                      |  |  |  | (D4s_v5)     |  |  (NV/NC + spot)      |  |  |  |
                      |  |  |  +--------------+  +----------------------+  |  |  |
                      |  |  +----------------------------------------------+  |  |
                      |  |                                                    |  |
                      |  |  +--------+  +------------------+  +-----------+   |  |
                      |  |  |  ACR   |  |  Managed         |  |  Blob     |   |  |
                      |  |  |(images)|  |  Identities (WI) |  |  Storage  |   |  |
                      |  |  +--------+  +------------------+  +-----------+   |  |
                      |  +----------------------------------------------------+  |
                      +----------------------------------------------------------+
```

## Pushing images to ACR

> This is optional, because the official images are available under `ghcr.io/superlinked/`.

After `terraform apply`, push your SIE Docker images:

```bash
# Authenticate Docker to ACR
az acr login --name $(terraform output -raw acr_login_server | cut -d. -f1)

# Push server image
docker tag sie-server:latest $(terraform output -raw acr_server_repository_url):latest
docker push $(terraform output -raw acr_server_repository_url):latest

# Push gateway image
docker tag sie-gateway:latest $(terraform output -raw acr_gateway_repository_url):latest
docker push $(terraform output -raw acr_gateway_repository_url):latest

# Push sie-config image
docker tag sie-config:latest $(terraform output -raw acr_config_repository_url):latest
docker push $(terraform output -raw acr_config_repository_url):latest
```

## Model cache and payload store

SIE clusters benefit from two object-store backed features using Azure Blob Storage:

- **Model cache**: pre-staged model weights in the `models` container, so workers cold-start from blob storage rather than re-downloading from Hugging Face on every pod spin-up.
- **Payload store**: large work-item payloads (images, long documents that exceed the 1 MiB NATS in-band budget) in the `payloads` container, written by the gateway and read once by the worker. Garbage-collected by a runtime TTL plus a blob lifecycle rule.

Set `create_model_cache = true` and the module:

1. Provisions a managed storage account with public access disabled and a lifecycle rule that deletes blobs in the `payloads` container after one day (configurable via `model_cache_payload_expiration_days`).
2. Creates two blob containers (`models` and `payloads`) with private access.
3. Assigns `Storage Blob Data Reader` on the `models` container and `Storage Blob Data Contributor` on the `payloads` container to the SIE workload identity. Workers can read weights but cannot delete or overwrite them; the gateway can write and delete payload refs but cannot touch weights.

After apply, pass the storage into Helm:

```bash
helm upgrade --install sie-cluster oci://ghcr.io/superlinked/charts/sie-cluster \
  --create-namespace -n sie \
  --set serviceAccount.annotations."azure\.workload\.identity/client-id"="$(terraform output -raw sie_workload_identity_client_id)" \
  $(terraform output -raw model_cache_helm_args)
```

## Security features

This module follows Azure security best practices out of the box:

- **Private cluster** — API server on private endpoint (optional, default on)
- **Workload Identity** — pods use Azure managed identities via OIDC, no service principal keys
- **Least-privilege IAM** — kubelet identity has only AcrPull; workload identity has container-scoped blob access
- **CNI Overlay networking** — pod IPs isolated from VNet address space
- **GPU taints** — GPU nodes are tainted so only GPU workloads schedule on them
- **Management lock** — deletion protection via Azure management lock (production default)
- **No admin credentials** — ACR admin disabled, no kubeconfig passwords stored

## Bring-your-own components

- **Container registry** — optional. The module manages an ACR by default (`create_container_registry = true`). Set `create_container_registry = false` to use an external registry; point the Helm chart at it via `gateway.image.repository`, `workers.common.image.repository`, and `config.image.repository`.
- **TLS certificate** — BYO. See the sie-cluster Helm chart README for TLS configuration options.
- **DNS / domain** — always BYO. After `terraform apply`, take the ingress controller's LoadBalancer IP and create an A record under a domain you control.
- **OIDC provider** — BYO. When `auth.enabled: true` in the chart, configure your identity provider (Entra ID, Okta, Auth0, etc.).

## Cleanup

```bash
terraform destroy
```

**Important**: GPU nodes can be expensive. Always destroy dev/test clusters when not in use. Spot VMs (`priority = "Spot"`) save ~60-80% but may be evicted.

If `deletion_protection = true` (default for production), you must first disable it:

```bash
terraform apply -var="deletion_protection=false"
terraform destroy
```
