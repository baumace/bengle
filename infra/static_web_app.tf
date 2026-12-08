# Azure Static Web Apps hosts the UI instead of a container app.
#
# The UI is `output: 'export'` -- a pure static build with no server-side rendering,
# served in the old container by `serve out --listen 3000`. That made it a file server
# in a box that scaled to zero, so a cold visitor waited ~45s (measured 2026-12-07) for
# files that never needed a container to exist. Static Web Apps has no cold start and
# distributes those files globally, where a container app serves only from eastus2 and
# queues every concurrent visitor through one replica.
#
# The Free tier costs nothing and includes custom domains with managed certificates:
# 100 GB/month of bandwidth, 2 custom domains, and a 250 MB app size limit against a
# build of a few megabytes. There is no SLA on Free, which is irrelevant here.
#
# `stapp` is the Cloud Adoption Framework abbreviation for this resource type, matching
# how cae-/ca-/cosmos-/loga- are used elsewhere in this config.
resource "azurerm_static_web_app" "ui" {
  name                = "stapp-bengle-ui"
  resource_group_name = azurerm_resource_group.bengle.name

  # Static Web Apps is only offered in a handful of regions; eastus2 is one, and it
  # matches every other resource here. The region picks where the management plane and
  # any managed functions live -- static content is served from edge locations
  # regardless, which is the whole point of moving here.
  location = var.location

  sku_tier = "Free"
  sku_size = "Free"

  # No repository_url or repository_branch. Those are for Azure's own GitHub
  # integration, which creates and commits a workflow file on your behalf. We deploy
  # from a workflow we control instead, authenticating with the api_key below.
  #
  # When you deploy with the api_key, Azure writes the repository URL and branch back
  # onto the resource from the running workflow. Terraform would then see values it
  # never declared and plan to remove them on every run, so they have to be ignored.
  lifecycle {
    ignore_changes = [
      repository_branch,
      repository_url,
    ]
  }

  # Azure defaults to true. Turned off deliberately: with it on, every pull request
  # gets its own deployed preview environment at a generated hostname. Dependabot
  # keeps several PRs open at once here, the Free tier caps concurrent previews, and
  # every preview draws on the same 100 GB/month bandwidth. Pull requests are already
  # verified by the build-only job in the workflow, which proves they compile without
  # deploying anything.
  preview_environments_enabled = false

  # Azure's remaining defaults, declared explicitly so plans stay clean -- the same
  # convention used for the container app environment's workload profile.
  public_network_access_enabled      = true
  configuration_file_changes_enabled = true
}

output "ui_static_web_app_hostname" {
  description = "Azure-generated hostname for the Static Web App, to verify it serves before any DNS is moved."
  value       = azurerm_static_web_app.ui.default_host_name
}

# The deployment token the GitHub Actions workflow authenticates with.
#
# This is the one real cost of moving off Container Apps: a long-lived secret, where the
# API deploys via OIDC with no stored credential at all. It is an acceptable trade
# because this token can only publish static files to this one site -- it holds no data
# and grants nothing on any other Azure resource. The API's identity, which can act on
# Azure resources, stays on OIDC.
#
# Marked sensitive so it is redacted from plan and apply output. It does land in state,
# which is only acceptable because state lives in a storage account gated by data-plane
# RBAC rather than a shared key. Read it with:
#   terraform output -raw ui_deployment_token
output "ui_deployment_token" {
  description = "Deployment token for the Static Web Apps GitHub Actions workflow."
  value       = azurerm_static_web_app.ui.api_key
  sensitive   = true
}
