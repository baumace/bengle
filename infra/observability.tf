# Backs the Container Apps environment's log destination. PerGB2018 is the only
# current SKU for new workspaces; the legacy per-node SKUs are retired.
#
# The first 5 GB of ingestion per month is free and retention up to 31 days costs
# nothing, so 30 days of retention on this workload is genuinely $0.
resource "azurerm_log_analytics_workspace" "bengle" {
  name                = "loga-bengle"
  location            = var.location
  resource_group_name = azurerm_resource_group.bengle.name

  sku               = "PerGB2018"
  retention_in_days = 30

  # Shared-key ingestion is still permitted. The Container Apps environment uses
  # the workspace's shared key to ship logs, so disabling this would break log
  # delivery -- unlike Cosmos, there is no managed-identity path configured here.
  local_authentication_enabled = true

  # Bounds the only unbounded cost in the stack. Ingestion is free to 5 GB/month
  # and $2.76/GB after that (verified against the Azure retail pricing API), so the
  # cap's job is to keep even a total runaway inside the monthly budget:
  #
  #   0.2 GB/day x 31 days = 6.2 GB   ->  1.2 GB billable  ->  ~$3.31 worst case
  #
  # Measured ingestion over the last 31 days was zero on 28 of them and rounded to
  # 0.0000 GB on the other three, so 200 MB/day is roughly three orders of magnitude
  # of headroom -- generous for a debugging session, tight enough that a
  # crash-looping container cannot produce a surprising bill.
  #
  # The trade-off is real: once the cap is hit, ingestion stops until the next UTC
  # day and those logs are lost. For this workload that is the right way round --
  # hitting the cap is itself the signal that something is wrong.
  daily_quota_gb = 0.2
}
