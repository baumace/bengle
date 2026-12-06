# Identity and permissions for the GitHub Actions deploy pipeline.
#
# The Entra app registration and its federated credentials are NOT managed here.
# Entra objects live in the directory, not in Azure Resource Manager, so they would
# need the separate `azuread` provider. They were created in the Portal and are
# referenced below only by the service principal's object id. A role assignment is
# the bridge between the two worlds: an ARM resource with a scope, pointing at a
# directory object by bare GUID.

variable "github_deploy_principal_id" {
  description = <<-DESC
    Object id of the SERVICE PRINCIPAL for the gh-bengle-deploy app registration --
    not the app registration's own object id, which is a different GUID and will not
    work in a role assignment. Resolve it with:
      az ad sp show --id <application-client-id> --query id -o tsv
  DESC
  type        = string
  default     = "e2ee2a95-1c0e-4cd6-810c-9d31612b73ba"
}

# A custom role rather than the built-in `Container Apps Contributor`.
#
# That role grants `Microsoft.App/containerApps/*/write`, which requires an
# intermediate path segment, while the operation a deploy actually performs is the
# bare `Microsoft.App/containerApps/write` (confirmed via
# `az provider operation show --namespace Microsoft.App`). Microsoft does not
# document how wildcards match across segment boundaries, so whether that built-in
# role permits its own namesake operation is genuinely unclear. Naming the five
# operations explicitly removes the question.
#
# Every action below maps to a specific command the workflow runs:
#   containerApps/read            -> az containerapp show
#   containerApps/write           -> az containerapp update
#   containerApps/revisions/read  -> az containerapp revision show
#   managedEnvironments/read      -> read by the update call
#   managedEnvironments/join/action -> the update re-asserts the environment link
#
# Deliberately NOT granted, each of which Contributor would have included:
#   containerApps/delete                 a deploy never deletes an app
#   containerApps/listsecrets/action     would expose the app's configured secrets
#   containerApps/exec/action            shell access into a running container
#   containerApps/logstream/action       not needed by the pipeline
#   managedEnvironments/write | delete   the pipeline does not own the environment
#   anything at all on Cosmos, the storage account, or Log Analytics
resource "azurerm_role_definition" "gh_deploy" {
  name        = "bengle-containerapp-deployer"
  scope       = azurerm_resource_group.bengle.id
  description = "Update the Bengle container apps' image and read their revisions. Nothing else."

  permissions {
    actions = [
      "Microsoft.App/containerApps/read",
      "Microsoft.App/containerApps/write",
      "Microsoft.App/containerApps/revisions/read",
      "Microsoft.App/managedEnvironments/read",
      "Microsoft.App/managedEnvironments/join/action",
      "Microsoft.Resources/subscriptions/resourceGroups/read",
    ]
    not_actions = []
  }

  # Restricting where this role may be assigned, not just what it permits. The
  # definition cannot be used anywhere outside this resource group.
  assignable_scopes = [azurerm_resource_group.bengle.id]
}

# Scoped to the resource group rather than to each container app individually.
# That is already effectively minimal here: the actions above name only container
# apps and managed environments, and rg-bengle contains exactly two apps and one
# environment. Cosmos, Log Analytics and the state storage account are untouched
# because no granted action applies to them -- the role type narrows the blast
# radius as much as the scope does.
resource "azurerm_role_assignment" "gh_deploy" {
  scope              = azurerm_resource_group.bengle.id
  role_definition_id = azurerm_role_definition.gh_deploy.role_definition_resource_id
  principal_id       = var.github_deploy_principal_id

  # Stated explicitly to avoid a race on a freshly created service principal:
  # without it Azure tries to look the principal up to infer its type, which can
  # fail while directory replication is still catching up.
  principal_type = "ServicePrincipal"
}
