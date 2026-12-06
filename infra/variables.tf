variable "subscription_id" {
  description = "Azure subscription to deploy into (the 'sandbox' subscription)."
  type        = string
  default     = "14b870b5-a0e7-4f83-9988-bf561c526556"
}

variable "resource_group_name" {
  description = "Resource group holding the Bengle workload."
  type        = string
  default     = "rg-bengle"
}

# The resource group was created in East US, but every resource inside it lives in
# East US 2. A resource group's location only determines where its own metadata is
# stored -- it does not constrain where resources in it can be deployed. Keeping
# these as separate variables records that intentional mismatch rather than hiding it.
variable "resource_group_location" {
  description = "Location of the resource group's metadata."
  type        = string
  default     = "eastus"
}

variable "location" {
  description = "Location for the workload resources themselves."
  type        = string
  default     = "eastus2"
}

variable "budget_contact_emails" {
  description = "Addresses notified when a budget threshold is crossed."
  type        = list(string)
  default     = ["baumjay@proton.me"]
}
