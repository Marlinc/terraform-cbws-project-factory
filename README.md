# CBWS project factory

This module creates a CBWS project with a recommended baseline. It is modelled on
[terraform-google-modules/project-factory](https://github.com/terraform-google-modules/terraform-google-project-factory),
adapted to CBWS.

## What it does

1. Creates the project, optionally in a folder (`parent`) and with its own
   billing account (`billing_account`).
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

The provider gets the signing keys from the issuer, so key rotation needs no
action. Set `jwks_json` only for an issuer whose keys cannot be fetched, for
example a Kubernetes cluster with a private API server. You must then keep
those keys current yourself. This needs provider version 1.21 or later.

## Folders and billing

The module places a project in a folder with `parent`, but it does not create
folders. Create them with `cbws_folder` in the configuration that calls the
module.

A project without its own billing account is billed against the account of
its nearest folder that has one, or else of its organization. Set the billing
account once on a folder with `cbws_folder_billing_info`, and set
`billing_account` on the module only for a project that must be billed
differently. The account must belong to the organization of the project.

Folders need provider version 1.22 or later. Billing accounts need 1.23 or
later.

## Known issues

- **Some services are in preview.** To enable a service, the account that
  runs Terraform needs access to that service. Without it, the error is
  `service <name> could not be found`. At the moment this applies to
  `compute.cbws.cloud` and to `sts.cbws.cloud`, which `ci_oidc` needs. Ask
  CBWS support for access.
- **Destroying a project fails when a dependency service is still enabled.**
  Enabling a service also enables the services it depends on. For example,
  `compute.cbws.cloud` enables `undercloud.cbws.cloud`. Terraform disables only
  the services it enabled, and a project with an enabled service cannot be
  deleted. Disable the remaining services before you destroy, for example:
  `cbws -p <project> services disable undercloud.cbws.cloud`.
- **Destroying a project with `billing_account` set can fail.** The role
  `services/billing.cbws.cloud/roles/info-editor` can set the billing account of
  a project, but it cannot remove it. Deleting the project removes its billing
  info. Before you destroy the whole project, remove the billing info from the
  state:
  `terraform state rm 'module.<name>.cbws_project_billing_info.this[0]'`.
  To remove only `billing_account` and keep the project, you need an account
  that can delete billing info.

## OpenTofu

The module works with OpenTofu. The provider is on registry.terraform.io, not
on registry.opentofu.org, so the module declares the full address
`registry.terraform.io/cbws/cbws`. Use the same address in your own
configuration. In Terraform, it is the same provider as `cbws/cbws`.

The CBWS OCI mirror does not work with OpenTofu 1.11 without credentials. The
registry refuses the token request that OpenTofu sends first.

## Testing

### Unit tests

The unit tests use a mock provider. They need no credentials and create
nothing.

```sh
terraform init
terraform test
```

### End-to-end tests

`tests/e2e` creates a real project, checks it with `verify.sh`, checks that a
second plan is empty, and destroys it. The `e2e` workflow runs it on pushes to
`main`, on pull requests from this repository, and every week.

The workflow signs in through workload identity federation and impersonates a
service account. `tests/e2e/setup` holds the one-time setup for that trust.
The service account also needs `services/projects.cbws.xyz/roles/creator` on
the test organization. Set these repository variables:

| Variable | Value |
|---|---|
| `CBWS_PROVIDER` | Workload identity provider, `projects/<project>/workloadIdentityPools/<pool>/providers/<provider>` |
| `CBWS_SERVICE_ACCOUNT` | Email of the e2e service account |
| `CBWS_PROJECT` | Project that holds the service account |
| `CBWS_ORG` | UUID of the organization to create test projects in |
| `CBWS_E2E_PARENT` | Optional. Folder for the test projects, `folders/<uuid>`. Empty creates them in the organization. |
| `CBWS_E2E_BILLING_ACCOUNT` | Optional. Billing account for the test projects, `organizations/<uuid>/billingAccounts/<uuid>`. Empty inherits billing. |
