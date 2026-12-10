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

## Credentials

Azure comes from the signed-in `az` principal. DNS does not: the records in `dns.tf`
live in the `acebaum.com` zone at Cloudflare, and the Cloudflare provider reads its
token from the environment.

```sh
set -a; . ~/.config/cloudflare.env; set +a   # exports CLOUDFLARE_API_TOKEN
terraform plan
```

The token is scoped to `Zone : DNS : Edit` on `acebaum.com` alone. It is read from the
environment rather than passed as a Terraform variable so that it never lands in a
committed `tfvars` file and never lands in state -- provider configuration is not
persisted. Without it, `plan` fails on Cloudflare authentication.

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
