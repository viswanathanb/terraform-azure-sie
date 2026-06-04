# SIE Model Cache and Payload Store - Azure Blob Storage
#
# Provisions a managed storage account with two blob containers:
#   - models/    Model weights (read by workers at startup)
#   - payloads/  Large work-item payloads (written by gateway, read by workers)
#
# Each container has its own scoped role assignment (see iam.tf).
# Opt-in via `var.create_model_cache = true`.

locals {
  effective_model_cache_location = (
    var.model_cache_location != ""
    ? var.model_cache_location
    : var.location
  )

  # Storage account names: alphanumeric, 3-24 chars, globally unique
  model_cache_storage_account_name = (
    var.create_model_cache
    ? substr(replace("${var.cluster_name}siemodelcache", "-", ""), 0, 24)
    : null
  )

  managed_model_cache_account = (
    var.create_model_cache
    ? azurerm_storage_account.model_cache[0].name
    : null
  )
}

resource "azurerm_storage_account" "model_cache" {
  count = var.create_model_cache ? 1 : 0

  name                          = local.model_cache_storage_account_name
  resource_group_name           = local.rg_name
  location                      = local.effective_model_cache_location
  account_tier                  = var.model_cache_account_tier
  account_replication_type      = var.model_cache_replication_type
  min_tls_version               = "TLS1_2"
  public_network_access_enabled = false
  allow_nested_items_to_be_public = false

  blob_properties {
    versioning_enabled = var.model_cache_versioning_enabled

    delete_retention_policy {
      days = 7
    }
  }

  tags = local.resource_tags
}

resource "azurerm_storage_container" "models" {
  count = var.create_model_cache ? 1 : 0

  name                  = "models"
  storage_account_id    = azurerm_storage_account.model_cache[0].id
  container_access_type = "private"
}

resource "azurerm_storage_container" "payloads" {
  count = var.create_model_cache ? 1 : 0

  name                  = "payloads"
  storage_account_id    = azurerm_storage_account.model_cache[0].id
  container_access_type = "private"
}

# Lifecycle management policy for payload expiration.
# The gateway's runtime TTL (payloadStore.ttlSeconds, 300s default) is the
# primary GC; this lifecycle rule is the safety net for orphans left behind
# by crashes between PutObject and queue ack.
resource "azurerm_storage_management_policy" "payload_expiry" {
  count = var.create_model_cache ? 1 : 0

  storage_account_id = azurerm_storage_account.model_cache[0].id

  rule {
    name    = "expire-payloads"
    enabled = true

    filters {
      prefix_match = ["payloads/"]
      blob_types   = ["blockBlob"]
    }

    actions {
      base_blob {
        delete_after_days_since_creation_greater_than = var.model_cache_payload_expiration_days
      }
    }
  }
}
