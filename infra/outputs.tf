output "api_url" {
  description = "Public HTTPS endpoint for the API."
  value       = "https://${local.api_fqdn}"
}

output "ui_url" {
  description = "Public HTTPS endpoint for the UI."
  value       = "https://${local.ui_fqdn}"
}

output "api_principal_id" {
  description = "System-assigned identity of the API, which holds the Cosmos data-plane role."
  value       = azurerm_container_app.api.identity[0].principal_id
}

output "cosmos_endpoint" {
  description = "Cosmos account endpoint injected into the API as Cosmos__Endpoint."
  value       = azurerm_cosmosdb_account.bengle.endpoint
}

# Needed as the asuid.<subdomain> TXT record value when binding a custom domain.
output "custom_domain_verification_id" {
  description = "Value for the asuid TXT record proving domain ownership to Azure."
  value       = azurerm_container_app_environment.bengle.custom_domain_verification_id
}
