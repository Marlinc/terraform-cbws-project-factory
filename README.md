# CBWS project factory

This module creates a CBWS project with a recommended baseline. It is modelled on
[terraform-google-modules/project-factory](https://github.com/terraform-google-modules/terraform-google-project-factory),
adapted to CBWS.

## What it does

1. Creates the project.
2. Enables the services that you list. The module adds the IAM service when it
   creates service accounts or CI access.
3. Gives project roles to groups. People get access through groups, not as
   individual users.
4. Creates service accounts. Each account starts with no roles. You grant only
   the roles that the workload needs.
5. Optional: gives service accounts the `shared-network-user` role on private
   networks in other projects, for example a central network project.
6. Optional: sets up keyless CI access through workload identity federation.
   The CI job impersonates a service account. No service account key is
   created.

## Recommendations that the module applies

- Give access to groups. CBWS groups contain users only, so service accounts
  get their roles directly.
- Use one service account for each workload, with only the roles that the
  workload needs.
- Do not use service account keys for CI. Use `ci_oidc`.
- Set an `attribute_condition` on every CI provider. The module refuses a
  provider without one. Without a condition, every token that the issuer signs
  is accepted, which for `gitlab.com` means every project on it.

CBWS projects have no default service accounts and no default networks, so the
module has nothing to remove.

## Usage

```hcl
module "project" {
  source = "github.com/marlinc/terraform-cbws-project-factory?ref=v0.1.0"

  project_id = "shop-prod"
  services   = ["compute.cbws.cloud"]

  group_roles = {
    "shop-admins@example.com" = ["roles/owner"]
  }

  service_accounts = {
    "shop-runtime" = {
      project_roles = ["services/compute.cbws.cloud/roles/image-user"]
    }
  }
}
```

See [examples/basic](examples/basic) and [examples/gitlab-ci](examples/gitlab-ci).

## CI access

The `external_account_configs` output gives one JSON document for each CI
provider. The document contains no secret. Put it in the CI repository and set
`CBWS_CREDENTIALS` to its path. The job must write its ID token to
`/tmp/cbws-id-token`. Refer to the provider guide "Running the provider with
workload identity" for the GitLab job configuration.

The provider does not get the JWKS from the issuer. Update `jwks_json` when the
issuer changes its signing keys.

## Not yet supported

The CBWS platform has folders and billing accounts, but the public provider
does not manage them yet. The module will add `folder_id` and
`billing_account_id` inputs when the provider supports them.

## Testing

The tests use a mock provider. They need no credentials and create nothing.

```sh
terraform init
terraform test
```

The `cbws/cbws` provider is published on registry.terraform.io only. OpenTofu
cannot install it as `cbws/cbws` until it is also on registry.opentofu.org.
