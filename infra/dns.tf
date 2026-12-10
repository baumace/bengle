# Public hostnames for Bengle on acebaum.com.
#
# Two names, both one label deep:
#
#   bengle.acebaum.com      -> the UI, on Azure Static Web Apps
#   bengle-api.acebaum.com  -> the API, on Azure Container Apps
#
# One label is not a style preference. Cloudflare's free Universal SSL covers the apex
# and *.acebaum.com and stops there, so api.bengle.acebaum.com could never get a free
# Cloudflare certificate -- covering it needs Advanced Certificate Manager at $10/month,
# which is this project's entire budget. Project-first hyphenation still groups a
# project's records together in every listing, which is the only thing nesting bought.
#
# Records are declared here, beside the resources they point at, so a single apply
# creates each record and then the Azure binding that depends on it resolving. The
# alternative -- editing the zone by hand -- is how a wildcard on this domain ended up
# pointing at a released DigitalOcean IP for months, where anyone who claimed that IP
# could have obtained a valid certificate for *.acebaum.com.

# ---------------------------------------------------------------------------
# Cloudflare records
# ---------------------------------------------------------------------------

# proxied = false on every record here, and that is the single most important line in
# this file. With the orange cloud on, Cloudflare terminates TLS itself, so Azure can
# neither complete domain validation nor serve the certificate it issued. The failure
# presents as a certificate error rather than a routing one, which sends you looking in
# the wrong place entirely.
#
# ttl = 300 rather than 1 ("automatic"): automatic is meaningful for proxied records,
# where Cloudflare answers from its own edge. For a grey-cloud CNAME the TTL is what
# resolvers actually cache, and 5 minutes keeps a future cutover cheap to reverse.

resource "cloudflare_dns_record" "bengle_ui" {
  zone_id = var.cloudflare_zone_id

  # The full name, not the `bengle` label alone. The provider warns on relative names,
  # and a relative name that is silently treated as absolute creates
  # bengle.acebaum.com.acebaum.com -- which resolves for nobody and looks like a
  # propagation delay.
  name    = "bengle.${var.root_domain}"
  type    = "CNAME"
  content = azurerm_static_web_app.ui.default_host_name
  ttl     = 300
  proxied = false

  comment = "Bengle UI -> Azure Static Web Apps. Terraform-managed; do not edit here."
}

resource "cloudflare_dns_record" "bengle_api" {
  zone_id = var.cloudflare_zone_id

  name = "bengle-api.${var.root_domain}"
  type = "CNAME"

  # Built from the environment's default domain via local.api_fqdn, so this follows
  # along if the environment is ever recreated with a new domain suffix.
  content = local.api_fqdn
  ttl     = 300
  proxied = false

  comment = "Bengle API -> Azure Container Apps. Terraform-managed; do not edit here."
}

# Proves to Azure that we control bengle-api.acebaum.com before it will bind the name
# or issue a certificate for it. Container Apps needs this; Static Web Apps does not,
# because cname-delegation treats the CNAME itself as the proof.
#
# The asuid. prefix is Azure's, and it belongs to the same category as _dmarc or
# _acme-challenge: a protocol namespace, not a hostname we chose. Note the binding
# resource below takes the name *without* this prefix.
resource "cloudflare_dns_record" "bengle_api_asuid" {
  zone_id = var.cloudflare_zone_id

  name = "asuid.bengle-api.${var.root_domain}"
  type = "TXT"

  # Environment-scoped despite being read off the app: every container app in
  # cae-bengle reports the same verification id, so a second app on this environment
  # would reuse this exact value under its own asuid name.
  content = azurerm_container_app.api.custom_domain_verification_id
  ttl     = 300

  comment = "Azure domain ownership proof for bengle-api. Terraform-managed."
}

# ---------------------------------------------------------------------------
# Azure bindings
# ---------------------------------------------------------------------------

# cname-delegation, because this is a subdomain. An apex binding would have to use
# dns-txt-token, whose validation Azure performs asynchronously and which Terraform
# explicitly does not wait for -- so an apex binding cannot be one clean apply the way
# this can. cname-delegation also leaves validation_token empty, so there is nothing
# further to wire up.
#
# validation_type forces replacement when changed, so this choice is not a cheap thing
# to revisit later.
#
# Terraform *does* poll DNS for CNAME validation, which is why depends_on matters here:
# without it Terraform could create the binding before the record exists and fail on a
# domain that was always going to be fine. An implicit dependency is not enough,
# because domain_name is built from variables rather than from the record resource.
resource "azurerm_static_web_app_custom_domain" "ui" {
  static_web_app_id = azurerm_static_web_app.ui.id
  domain_name       = "bengle.${var.root_domain}"
  validation_type   = "cname-delegation"

  depends_on = [cloudflare_dns_record.bengle_ui]
}

# No certificate arguments, which is how you ask for Azure's free managed certificate --
# passing container_app_environment_certificate_id is for a certificate you bring
# yourself, and certificate_binding_type is only valid alongside it.
#
# Azure then fills both fields in asynchronously once it has issued the certificate.
# Terraform would read those back as drift and, because both force replacement, plan to
# destroy and recreate the binding on every single run. Hence ignore_changes -- this is
# the documented pattern for a managed certificate, not a workaround.
resource "azurerm_container_app_custom_domain" "api" {
  # Without the asuid. prefix, deliberately: the TXT record needs it, the binding
  # must not have it.
  name             = "bengle-api.${var.root_domain}"
  container_app_id = azurerm_container_app.api.id

  lifecycle {
    ignore_changes = [
      certificate_binding_type,
      container_app_environment_certificate_id,
    ]
  }

  # Both records, not just the CNAME. Azure checks the TXT proof and the CNAME target
  # together, and issuing the managed certificate can take several minutes after they
  # are both in place.
  depends_on = [
    cloudflare_dns_record.bengle_api,
    cloudflare_dns_record.bengle_api_asuid,
  ]
}

output "ui_custom_domain_url" {
  description = "Public URL for the UI once DNS and the certificate are live."
  value       = "https://${azurerm_static_web_app_custom_domain.ui.domain_name}"
}

output "api_custom_domain_url" {
  description = "Public URL for the API once DNS and the certificate are live."
  value       = "https://${azurerm_container_app_custom_domain.api.name}"
}
