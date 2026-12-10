terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }

    # DNS for acebaum.com lives at Cloudflare, so the records that point at these
    # Azure resources are declared here beside them -- one apply creates the record
    # and then the Azure binding that depends on it resolving.
    #
    # Pinned to 5.30 rather than ~> 5.0 for two specific reasons: the resource was
    # renamed from cloudflare_record to cloudflare_dns_record in v5 (and `value`
    # became `content`), and 5.26.0 shipped a regression that made every record plan
    # an in-place update on every run.
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.30"
    }
  }

  # Remote state in Azure Storage. This storage account lives in its own resource
  # group that Terraform does NOT manage -- if state lived inside rg-bengle, a
  # `terraform destroy` would delete the record of what it was destroying.
  #
  # use_azuread_auth authenticates as the signed-in principal via Entra instead of
  # a shared storage key, so there is no long-lived secret to store or rotate.
  # It requires "Storage Blob Data Contributor" on the account -- control-plane
  # Owner does not grant data-plane blob access.
  backend "azurerm" {
    resource_group_name  = "rg-bengle-tfstate"
    storage_account_name = "stbengletfstate"
    container_name       = "tfstate"
    key                  = "bengle.tfstate"
    use_azuread_auth     = true
  }
}

provider "azurerm" {
  subscription_id = var.subscription_id

  features {}
}

# Deliberately empty. The provider reads its credential from CLOUDFLARE_API_TOKEN in
# the environment, so the token never appears in a .tf file and never reaches state --
# provider configuration is not persisted, unlike a Terraform variable, which is how a
# token ends up committed in a tfvars file.
#
# The token is scoped to Zone : DNS : Edit on acebaum.com alone. Without it set,
# plan fails on authentication rather than doing anything surprising.
provider "cloudflare" {}
