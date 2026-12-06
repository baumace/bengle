# Adoption of the resources that already exist in Azure, created by hand in the
# Portal. Declarative `import` blocks (Terraform 1.5+) are preferable to the older
# `terraform import` CLI command: they are reviewable in a pull request, they run
# as part of a normal plan so you see exactly what would be adopted before anything
# is written to state, and they are idempotent.
#
# The goal of the first plan is "0 to add, 0 to change, 0 to destroy" with N to
# import. Anything else means the config above does not yet match reality.
#
# These blocks can be deleted once the import has been applied and state holds the
# resources -- they are a one-time migration, not permanent configuration.

locals {
  rg_id     = "/subscriptions/${var.subscription_id}/resourceGroups/${var.resource_group_name}"
  cosmos_id = "/subscriptions/${var.subscription_id}/resourceGroups/${var.resource_group_name}/providers/Microsoft.DocumentDB/databaseAccounts/cosmos-bengle"
}

import {
  to = azurerm_resource_group.bengle
  id = local.rg_id
}

import {
  to = azurerm_log_analytics_workspace.bengle
  id = "${local.rg_id}/providers/Microsoft.OperationalInsights/workspaces/loga-bengle"
}

import {
  to = azurerm_cosmosdb_account.bengle
  id = local.cosmos_id
}

import {
  to = azurerm_cosmosdb_sql_database.bengle
  id = "${local.cosmos_id}/sqlDatabases/bengle"
}

import {
  to = azurerm_cosmosdb_sql_container.players
  id = "${local.cosmos_id}/sqlDatabases/bengle/containers/players"
}

import {
  to = azurerm_cosmosdb_sql_role_assignment.api_data_reader
  id = "${local.cosmos_id}/sqlRoleAssignments/bf686211-b739-4f29-8704-183ed5bca423"
}

import {
  to = azurerm_container_app_environment.bengle
  id = "${local.rg_id}/providers/Microsoft.App/managedEnvironments/cae-bengle"
}

import {
  to = azurerm_container_app.api
  id = "${local.rg_id}/providers/Microsoft.App/containerApps/ca-bengle-api"
}

import {
  to = azurerm_container_app.ui
  id = "${local.rg_id}/providers/Microsoft.App/containerApps/ca-bengle-ui"
}
