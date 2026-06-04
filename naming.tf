# Centralized naming convention for SIE Azure resources.
# This file is the single source of truth - read by both Terraform and Python.
#
# Terraform: uses local.name_suffixes in main.tf
# Python: parses this file with python-hcl2 in tools/mise_tasks/cluster.py

locals {
  name_suffixes = {
    cluster           = ""
    vnet              = "-vnet"
    subnet            = "-subnet"
    nat_gateway       = "-natgw"
    nat_public_ip     = "-natgw-pip"
    identity_cluster  = "-aks-id"
    identity_nodes    = "-nodes-id"
    identity_workload = "-workload-id"
    acr               = "acr"
    resource_group    = "-rg"
  }
}
