# One-time setup for the e2e workflow. Apply it by hand with an account that
# administers the playground project.
#
# It lets GitHub Actions runs of this repository impersonate the e2e service
# account through the existing "ci" pool and "github" provider in playground.
# The account also needs services/projects.cbws.xyz/roles/creator on the
# organization the tests create projects in. Organization IAM cannot be set
# from Terraform yet, so grant that role in the panel.

terraform {
  required_providers {
    cbws = {
      source  = "cbws/cbws"
      version = ">= 1.20, < 2.0"
    }
  }
}

provider "cbws" {
  project = "playground"
}

locals {
  # Immutable GitHub subject format: owner@owner-id/repo@repo-id.
  repository = "Marlinc@1240253/terraform-cbws-project-factory@1484070694"

  subjects = [
    "repo:${local.repository}:ref:refs/heads/main",
    "repo:${local.repository}:pull_request",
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

output "service_account" {
  value = cbws_service_account.e2e.email
}
