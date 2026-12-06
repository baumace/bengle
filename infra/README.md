# Bengle infrastructure

Terraform configuration for the Bengle deployment in the `sandbox` subscription.

## One-time bootstrap

The remote state backend has to exist before Terraform can run, and it is
deliberately **not** managed by this configuration -- state must outlive a
`terraform destroy` of the workload it describes.

Created by hand:

- Resource group `rg-bengle-tfstate` (East US 2)
- Storage account (LRS, blob versioning on, public blob access off, TLS 1.2 min)
- Blob container `tfstate`
- `Storage Blob Data Contributor` on that account for whoever runs Terraform

Then set `storage_account_name` in `versions.tf` and:

```sh
terraform init
```

## Adopting the existing resources

Everything here was originally created in the Azure Portal. `imports.tf` holds
`import` blocks that bring those live resources under Terraform management without
recreating them.

```sh
terraform plan     # expect: N to import, 0 to add, 0 to change, 0 to destroy
terraform apply
```

A plan that wants to *change* or *destroy* anything means the config does not yet
match reality -- reconcile the config, never let it recreate live resources.

Once applied, `imports.tf` can be deleted.

## What Terraform does and does not own

Terraform owns the infrastructure. The GitHub Actions pipeline owns which image
version is running, deployed via `az containerapp update` with a commit-SHA tag.
The `image` field on both container apps is therefore under `ignore_changes`, so
plans do not try to revert a deploy.
