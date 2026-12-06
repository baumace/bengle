terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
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
