# One-time setup for the e2e workflow. Apply it by hand with an account that
# administers the playground project and the test organization.
#
# It lets GitHub Actions runs of this repository impersonate the e2e service
# account through the existing "ci" pool and "github" provider in playground.
# It also creates the E2E folder that the test projects are created in, and
# grants the e2e account only the roles it needs on that folder: creating
# projects and setting their billing account. Set the CBWS_E2E_PARENT
# repository variable to the folder output.

terraform {
  required_providers {
    cbws = {
      source  = "cbws/cbws"
      version = ">= 1.24, < 2.0"
    }
  }
}

provider "cbws" {
  project = "playground"
}

locals {
  # Organization the test projects are created in.
  organization = "908e6132-1eb9-11ea-939b-9c81b2f6bed2"

  # Immutable GitHub subject format: owner@owner-id/repo@repo-id.
  repository = "Marlinc@1240253/terraform-cbws-project-factory@1484070694"

  subjects = [
    "repo:${local.repository}:ref:refs/heads/main",
    "repo:${local.repository}:pull_request",
  ]

  folder_roles = [
    "services/projects.cbws.xyz/roles/creator",
    "services/billing.cbws.cloud/roles/info-editor",
  ]
}

data "cbws_project" "playground" {
  project = "playground"
}

resource "cbws_service_account" "e2e" {
  account_id   = "project-factory-e2e"
  display_name = "terraform-cbws-project-factory e2e"
}

resource "cbws_service_account_iam_member" "github" {
  for_each = toset(local.subjects)

  service_account_id = cbws_service_account.e2e.name
  role               = "services/iam.cbws.xyz/roles/service-account-token-generate"
  member             = "federated:sts.cbws.cloud/projects/${data.cbws_project.playground.unique_id}/workloadIdentityPools/ci/subject/${each.value}"
}

resource "cbws_folder" "e2e" {
  display_name = "E2E"
  parent       = "organizations/${local.organization}"
}

resource "cbws_folder_iam_member" "e2e" {
  for_each = toset(local.folder_roles)

  folder = cbws_folder.e2e.name
  role   = each.value
  member = "serviceAccount:${cbws_service_account.e2e.email}"
}

output "service_account" {
  value = cbws_service_account.e2e.email
}

output "folder" {
  description = "Value for the CBWS_E2E_PARENT repository variable."
  value       = cbws_folder.e2e.name
}
