# Serverless rather than provisioned throughput. Provisioned bills a 400 RU/s
# floor (~$23/mo) whether or not anything queries it; serverless bills per request
# (~$0.25 per million RUs), which for a ~1 MB dataset with sporadic reads rounds to
# zero. Serverless is the right model for spiky, low-volume, single-region work.
resource "azurerm_cosmosdb_account" "bengle" {
  name                = "cosmos-bengle"
  location            = var.location
  resource_group_name = azurerm_resource_group.bengle.name

  offer_type = "Standard"
  kind       = "GlobalDocumentDB"

  capabilities {
    name = "EnableServerless"
  }

  # Session is the Cosmos default and the right trade-off for a single-region app:
  # monotonic reads and read-your-writes within a session, without the RU surcharge
  # of Strong or the anomalies of Eventual.
  consistency_policy {
    consistency_level       = "Session"
    max_interval_in_seconds = 5
    max_staleness_prefix    = 100
  }

  geo_location {
    location          = var.location
    failover_priority = 0
  }

  # Continuous7Days is the free tier of continuous backup (point-in-time restore
  # within a 7-day window). Continuous30Days is billed, and periodic backup offers
  # no self-serve restore.
  backup {
    type = "Continuous"
    tier = "Continuous7Days"
  }

  minimal_tls_version           = "Tls12"
  public_network_access_enabled = true

  # On by default for every Cosmos account. It has no practical effect here --
  # automatic failover needs a second region to fail over to, and this account is
  # single-region -- but it is what Azure has set, so it is declared.
  automatic_failover_enabled = true

  # Added by the Portal when the account was created, not by us. defaultExperience
  # drives which blade the Portal shows; the hidden-* tags are Portal bookkeeping.
  # Declared rather than removed: stripping them would change nothing functionally
  # but would make the Portal UI behave oddly for no benefit.
  tags = {
    "defaultExperience"       = "Core (SQL)"
    "hidden-cosmos-mmspecial" = ""
    "hidden-workload-type"    = "Learning"
  }

  # Key-based auth is still enabled because local dev reads Cosmos:Key from .NET
  # user secrets. Setting this to false forces all access through Entra and would
  # break local dev until that is reworked -- a known open item, not an oversight.
  #
  # Note the inversion: local_authentication_disabled was deprecated in favour of
  # local_authentication_enabled, which is removed entirely in provider v5.
  local_authentication_enabled = true
}

resource "azurerm_cosmosdb_sql_database" "bengle" {
  name                = "bengle"
  resource_group_name = azurerm_resource_group.bengle.name
  account_name        = azurerm_cosmosdb_account.bengle.name
  # No throughput argument: serverless accounts cannot set one.
}

resource "azurerm_cosmosdb_sql_container" "players" {
  name                = "players"
  resource_group_name = azurerm_resource_group.bengle.name
  account_name        = azurerm_cosmosdb_account.bengle.name
  database_name       = azurerm_cosmosdb_sql_database.bengle.name

  # /type is a low-cardinality key, which is normally an anti-pattern because it
  # concentrates data in few logical partitions. It is fine here only because the
  # whole dataset is ~1 MB -- far below the 20 GB logical partition limit. If this
  # data grew, this is the first thing that would need to change.
  partition_key_paths   = ["/type"]
  partition_key_version = 2

  indexing_policy {
    indexing_mode = "consistent"

    included_path {
      path = "/*"
    }

    # Cosmos auto-excludes /"_etag"/? from indexing on every container, but the
    # azurerm provider does not surface that exclusion when it reads the container
    # back. Declaring it therefore produces a diff that never converges: Terraform
    # sees it missing from state, adds it, reads state again, still sees it
    # missing. Omitted deliberately -- Azure keeps the exclusion regardless.
  }
}

# Data-plane RBAC. This is the one thing with no Portal UI at all -- control-plane
# IAM (Owner, Contributor) grants permission to manage the Cosmos account but zero
# permission to read documents inside it. Those are separate permission systems.
#
# 00000000-0000-0000-0000-000000000001 is the built-in Cosmos DB Built-in Data
# Reader role. Scoped to the single container rather than the account, so the API
# cannot read any future container it has no business reading.
resource "azurerm_cosmosdb_sql_role_assignment" "api_data_reader" {
  name                = "bf686211-b739-4f29-8704-183ed5bca423"
  resource_group_name = azurerm_resource_group.bengle.name
  account_name        = azurerm_cosmosdb_account.bengle.name

  role_definition_id = "${azurerm_cosmosdb_account.bengle.id}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000001"
  principal_id       = azurerm_container_app.api.identity[0].principal_id
  scope              = "${azurerm_cosmosdb_account.bengle.id}/dbs/${azurerm_cosmosdb_sql_database.bengle.name}/colls/${azurerm_cosmosdb_sql_container.players.name}"
}
