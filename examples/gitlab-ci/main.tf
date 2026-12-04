# A project that a GitLab CI pipeline deploys to without a service account key.
# Only protected pipelines on main in one GitLab project can impersonate the
# deployer account.

terraform {
  required_providers {
    cbws = {
      source = "cbws/cbws"
    }
  }
}

provider "cbws" {}

variable "gitlab_jwks_json" {
  description = "The GitLab instance's JWKS, from https://<gitlab>/oauth/discovery/keys. Update it when GitLab rotates its keys."
  type        = string
}

locals {
  gitlab_project = "my-group/infrastructure"
}

module "project" {
  source = "../.."

  project_id = "infra-prod"

  group_roles = {
    "platform@example.com" = ["roles/owner"]
  }

  service_accounts = {
    "deployer" = {
      display_name  = "GitLab CI deployer"
      project_roles = ["roles/editor"]
      # Let the platform team impersonate the deployer to debug what CI sees.
      impersonators = ["group:platform@example.com"]
    }
  }

  ci_oidc = {
    providers = {
      gitlab = {
        issuer_uri = "https://gitlab.example.com"
        jwks_json  = var.gitlab_jwks_json
        attributes = {
          project_path = "assertion.project_path"
          ref          = "assertion.ref"
        }
        attribute_condition = "assertion.project_path == '${local.gitlab_project}' && assertion.ref_protected == 'true'"
        service_account     = "deployer"
        subjects            = ["project_path:${local.gitlab_project}:ref_type:branch:ref:main"]
      }
    }
  }
}

# Commit this to the GitLab repository, for example as .cbws/external-account.json.
output "external_account_json" {
  value = module.project.external_account_configs["gitlab"]
}
