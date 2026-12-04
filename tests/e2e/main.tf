# End-to-end test configuration. It creates a real project, so run it only
# with credentials for a test organization. The workflow in
# .github/workflows/e2e.yml applies it, verifies the result with verify.sh,
# checks that a second plan is empty, and destroys it.

terraform {
  required_providers {
    cbws = {
      source  = "cbws/cbws"
      version = ">= 1.20, < 2.0"
    }
  }
}

provider "cbws" {}

variable "project_id" {
  description = "Unique ID for the test project, for example pf-e2e-<run id>."
  type        = string
}

variable "organization" {
  description = "Organization to create the test project in. Defaults to CBWS_ORG."
  type        = string
  default     = null
}

variable "github_jwks_json" {
  description = "GitHub Actions JWKS, from https://token.actions.githubusercontent.com/.well-known/jwks. Only used when test_ci_oidc is true."
  type        = string
  default     = "{\"keys\":[]}"
}

variable "test_ci_oidc" {
  description = "Also test ci_oidc. Off until sts.cbws.cloud is available to newly created projects."
  type        = bool
  default     = false
}

variable "impersonator" {
  description = "IAM member that the test grants impersonation of the workload account, for example the CI service account."
  type        = string
}

module "project" {
  source = "../.."

  project_id   = var.project_id
  display_name = "project-factory e2e"
  organization = var.organization

  services = ["compute.cbws.cloud"]

  service_accounts = {
    "e2e-workload" = {
      display_name  = "e2e workload"
      project_roles = ["services/compute.cbws.cloud/roles/image-user"]
      impersonators = [var.impersonator]
    }
  }

  ci_oidc = !var.test_ci_oidc ? null : {
    providers = {
      github = {
        issuer_uri = "https://token.actions.githubusercontent.com"
        jwks_json  = var.github_jwks_json
        attributes = {
          repository = "assertion.repository"
        }
        attribute_condition = "assertion.repository_owner == 'Marlinc'"
        service_account     = "e2e-workload"
        subjects            = ["repo:Marlinc@1240253/terraform-cbws-project-factory@1484070694:ref:refs/heads/main"]
      }
    }
  }
}

output "project_id" {
  value = module.project.project_id
}

output "project_unique_id" {
  value = module.project.project_unique_id
}

output "workload_email" {
  value = module.project.service_accounts["e2e-workload"].email
}

output "workload_identity_pool" {
  value = module.project.workload_identity_pool
}
