# Consumption-only environment: no workload profiles beyond the default, no VNet.
# This is what makes scale-to-zero and the free monthly grant (180k vCPU-seconds,
# 360k GiB-seconds, 2M requests per subscription) apply. A Dedicated workload
# profile would bill reserved capacity around the clock instead.
resource "azurerm_container_app_environment" "bengle" {
  name                = "cae-bengle"
  location            = var.location
  resource_group_name = azurerm_resource_group.bengle.name

  log_analytics_workspace_id = azurerm_log_analytics_workspace.bengle.id

  # Azure materializes this profile on every consumption-only environment even
  # though you never ask for it, so it has to be declared to match reality. The
  # zero counts are what "scale purely on demand" looks like -- a Dedicated
  # profile would carry real minimum/maximum node counts and bill for them.
  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
    maximum_count         = 0
    minimum_count         = 0
  }

  # zone_redundancy_enabled is deliberately omitted rather than set to false. The
  # provider only accepts it together with infrastructure_subnet_id, because zone
  # redundancy requires the environment to be injected into a VNet. There is no
  # VNet here, so the argument cannot be expressed at all -- and zone redundancy
  # would gain nothing for a single-replica workload while billing an hourly premium.
}

locals {
  # Built from the environment's own default domain rather than hardcoded, so these
  # stay correct if the environment is ever recreated with a new domain suffix.
  api_fqdn = "ca-bengle-api.${azurerm_container_app_environment.bengle.default_domain}"
  ui_fqdn  = "ca-bengle-ui.${azurerm_container_app_environment.bengle.default_domain}"

  # The API reads Cors__AllowedOrigins as one comma-separated string and splits it in
  # Program.cs, so this is a single env var rather than the Cors__AllowedOrigins__0,
  # __1 indexed form .NET would need to bind a real array.
  #
  # Three origins during the migration, which is two more than the end state wants.
  # A browser sends whatever hostname the page was loaded from, so every hostname the
  # UI can still be reached at has to be listed or its fetches fail CORS -- and a CORS
  # failure looks like an empty page, not an error.
  #
  # The custom domain is listed before it resolves, on purpose. Allowing an origin that
  # cannot yet send a request costs nothing, whereas moving DNS first would break every
  # fetch for as long as it took to notice and apply.
  #
  # Both Azure-generated hostnames come off this list once bengle.acebaum.com is
  # verified serving and ca-bengle-ui is retired.
  cors_allowed_origins = [
    "https://bengle.${var.root_domain}",
    "https://${azurerm_static_web_app.ui.default_host_name}",
    "https://${local.ui_fqdn}",
  ]
}

resource "azurerm_container_app" "api" {
  name                         = "ca-bengle-api"
  container_app_environment_id = azurerm_container_app_environment.bengle.id
  resource_group_name          = azurerm_resource_group.bengle.name

  # Single revision mode: each update replaces the previous revision and takes all
  # traffic. Multiple mode would allow blue/green traffic splitting, but needs
  # min_replicas >= 1 per revision to be useful -- which defeats scale-to-zero.
  revision_mode = "Single"

  # Azure's defaults, declared explicitly so plans stay clean. 100 inactive
  # revisions are retained for rollback; they cost nothing while scaled to zero.
  max_inactive_revisions = 100
  workload_profile_name  = "Consumption"

  # System-assigned rather than user-assigned: the identity's lifecycle is tied to
  # this app, so there is no orphaned principal left behind if the app is deleted.
  # This principal is what holds the Cosmos data-plane role assignment.
  identity {
    type = "SystemAssigned"
  }

  template {
    min_replicas = 0

    # The single most important cost control in this stack. Scale-to-zero alone is
    # not enough: anything polling the public FQDN more often than the 300s
    # cooldown keeps a replica alive 24/7. Capping at 1 replica bounds the worst
    # case to roughly the free grant instead of an unbounded fan-out.
    max_replicas = 1

    container {
      name = "ca-bengle-api"
      # Owned by the CD pipeline, not Terraform -- see the lifecycle block below.
      image = "docker.io/baumace/bengle-api:latest"

      # Benchmarked: 0.25 vCPU cold-starts in 18.3s, 0.5 in 6.0s, 1.0 in 3.4s, while
      # memory stays flat at ~56 MiB regardless. CPU is the only lever that matters
      # for cold start here, and 0.5 is the knee of that curve.
      cpu    = 0.5
      memory = "1Gi"

      env {
        name  = "Cosmos__Endpoint"
        value = azurerm_cosmosdb_account.bengle.endpoint
      }

      # Double underscore is .NET's configuration separator for nested keys, so this
      # binds to Configuration["Cosmos:Endpoint"]. A single underscore would not bind.
      env {
        name  = "Cors__AllowedOrigins"
        value = join(",", local.cors_allowed_origins)
      }

      # HTTP probes against the two health endpoints, replacing the TCP probes Azure
      # injected when this app was created in the Portal. A TCP probe only proves
      # something is listening: an API that is up but cannot authenticate to Cosmos
      # passed all three TCP probes and then served 500s.
      #
      # The three probes deliberately do NOT all point at the same endpoint.

      # Liveness -> /healthz, which runs no dependency checks and returns 200 whenever
      # the process can serve a request. It has to stay shallow: a liveness probe that
      # depended on Cosmos would restart the container on every downstream blip,
      # turning a transient problem into a crash loop that a restart cannot fix.
      liveness_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/healthz"
        initial_delay           = 2
        interval_seconds        = 10
        timeout                 = 5
        failure_count_threshold = 3
      }

      # Readiness -> /healthz as well, NOT /readyz, for a reason specific to this app:
      # max_replicas is 1. A steady-state readiness probe that depended on Cosmos would
      # pull the only replica out of rotation during a downstream blip and turn degraded
      # service into a total outage. Gating ongoing traffic on a dependency you cannot
      # fail over to is self-inflicted downtime.
      readiness_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/healthz"
        interval_seconds        = 5
        timeout                 = 5
        failure_count_threshold = 48
        success_count_threshold = 1
      }

      # Startup -> /readyz, the one place the Cosmos check belongs. Gating *initial*
      # traffic on "can this replica actually reach its data" is exactly right, and
      # unlike the other two it cannot cause a restart loop or remove a healthy replica.
      #
      # 48 failures at 5s = a 4 minute budget, generous because this app scales to zero
      # and a cold start pulls the image onto a fresh node first. The 5s interval also
      # matters: /readyz performs a Cosmos metadata read, so a 1s interval would mean
      # polling a downstream dependency every second during startup for no benefit.
      # timeout is 5s, above the 3s bound CosmosHealthCheck enforces internally, so the
      # probe reads a real 503 rather than cutting the connection mid-answer.
      startup_probe {
        transport               = "HTTP"
        port                    = 8080
        path                    = "/readyz"
        initial_delay           = 2
        interval_seconds        = 5
        timeout                 = 5
        failure_count_threshold = 48
      }
    }

    # The HTTP scaler Azure creates by default. It is what makes scale-to-zero
    # work: KEDA watches concurrent request count and scales 0 -> 1 on the first
    # request. Capped at max_replicas = 1 above, so the threshold only governs
    # the wake-up, never a fan-out.
    http_scale_rule {
      name                = "http-scaler"
      concurrent_requests = "10"
    }
  }

  ingress {
    external_enabled = true
    target_port      = 8080
    transport        = "auto"

    # allow_insecure_connections stays false: the ingress terminates TLS and
    # redirects plain HTTP, so nothing is served unencrypted.
    allow_insecure_connections = false

    # "ignore" means the ingress does not ask clients for a certificate. Azure's
    # default, and correct for a public API with no mTLS requirement.
    client_certificate_mode = "ignore"

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  lifecycle {
    # Terraform owns infrastructure; the CD pipeline owns which version is running.
    # Without this, every plan after a deploy would show the SHA-tagged image as
    # drift and try to revert it to the tag committed here.
    ignore_changes = [
      template[0].container[0].image,
    ]
  }
}

resource "azurerm_container_app" "ui" {
  name                         = "ca-bengle-ui"
  container_app_environment_id = azurerm_container_app_environment.bengle.id
  resource_group_name          = azurerm_resource_group.bengle.name
  revision_mode                = "Single"

  max_inactive_revisions = 100
  workload_profile_name  = "Consumption"

  template {
    min_replicas = 0
    max_replicas = 1

    container {
      name   = "ca-bengle-ui"
      image  = "docker.io/baumace/bengle-ui:latest"
      cpu    = 0.5
      memory = "1Gi"

      # The UI had no probes at all. It is a static export served by `serve`, so there
      # is no downstream to check and no asymmetry to design around -- a 200 on the
      # document root is the whole health story. All three therefore point at "/".
      liveness_probe {
        transport               = "HTTP"
        port                    = 3000
        path                    = "/"
        initial_delay           = 2
        interval_seconds        = 10
        timeout                 = 5
        failure_count_threshold = 3
      }

      readiness_probe {
        transport               = "HTTP"
        port                    = 3000
        path                    = "/"
        interval_seconds        = 5
        timeout                 = 5
        failure_count_threshold = 48
        success_count_threshold = 1
      }

      startup_probe {
        transport               = "HTTP"
        port                    = 3000
        path                    = "/"
        initial_delay           = 2
        interval_seconds        = 5
        timeout                 = 5
        failure_count_threshold = 48
      }
    }

    http_scale_rule {
      name                = "http-scaler"
      concurrent_requests = "10"
    }
  }

  ingress {
    external_enabled           = true
    target_port                = 3000
    transport                  = "auto"
    allow_insecure_connections = false

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  lifecycle {
    ignore_changes = [
      template[0].container[0].image,
    ]
  }
}
