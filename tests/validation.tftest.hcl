# Input validation tests. Each run must fail on the named check.

mock_provider "cbws" {}

variables {
  project_id = "test-project"
}

run "rejects_invalid_project_id" {
  command = plan

  variables {
    project_id = "Bad_Project"
  }

  expect_failures = [var.project_id]
}

run "rejects_too_long_project_id" {
  command = plan

  variables {
    project_id = "a-project-name-that-is-far-too-long"
  }

  expect_failures = [var.project_id]
}

run "rejects_short_service_account_id" {
  command = plan

  variables {
    service_accounts = { "ci" = {} }
  }

  expect_failures = [var.service_accounts]
}

run "rejects_malformed_parent" {
  command = plan

  variables {
    parent = "folders/e2e"
  }

  expect_failures = [var.parent]
}

run "rejects_parent_in_other_organization" {
  command = plan

  variables {
    organization = "00000000-0000-0000-0000-0000000000aa"
    parent       = "organizations/00000000-0000-0000-0000-0000000000bb"
  }

  expect_failures = [cbws_project.this]
}

# Without organization, the provider would create the project in its default
# organization, and deriving organization from parent would let a parent-only
# edit replace the project. Both are prevented by requiring organization.
run "rejects_organization_parent_without_organization" {
  command = plan

  variables {
    parent = "organizations/00000000-0000-0000-0000-0000000000bb"
  }

  expect_failures = [cbws_project.this]
}

run "accepts_parent_matching_organization" {
  command = plan

  variables {
    organization = "00000000-0000-0000-0000-0000000000aa"
    parent       = "organizations/00000000-0000-0000-0000-0000000000aa"
  }
}

run "rejects_malformed_billing_account" {
  command = plan

  variables {
    billing_account = "billingAccounts/00000000-0000-0000-0000-0000000000dd"
  }

  expect_failures = [var.billing_account]
}

run "rejects_billing_account_of_other_organization" {
  command = plan

  variables {
    organization    = "00000000-0000-0000-0000-0000000000aa"
    billing_account = "organizations/00000000-0000-0000-0000-0000000000bb/billingAccounts/00000000-0000-0000-0000-0000000000dd"
  }

  expect_failures = [cbws_project_billing_info.this[0]]
}

run "rejects_group_key_with_prefix" {
  command = plan

  variables {
    group_roles = { "group:platform@example.com" = ["roles/owner"] }
  }

  expect_failures = [var.group_roles]
}

run "rejects_ci_provider_without_attribute_condition" {
  command = plan

  variables {
    service_accounts = { "deployer" = {} }
    ci_oidc = {
      providers = {
        gitlab = {
          issuer_uri          = "https://gitlab.com"
          jwks_json           = "{\"keys\":[]}"
          attribute_condition = " "
          service_account     = "deployer"
          subjects            = ["project_path:group/infra:ref_type:branch:ref:main"]
        }
      }
    }
  }

  expect_failures = [var.ci_oidc]
}

run "rejects_ci_provider_with_unknown_service_account" {
  command = plan

  variables {
    ci_oidc = {
      providers = {
        gitlab = {
          issuer_uri          = "https://gitlab.com"
          jwks_json           = "{\"keys\":[]}"
          attribute_condition = "assertion.project_path == 'group/infra'"
          service_account     = "does-not-exist"
          subjects            = ["project_path:group/infra:ref_type:branch:ref:main"]
        }
      }
    }
  }

  expect_failures = [cbws_sts_workload_identity_pool_provider.this["gitlab"]]
}

run "rejects_network_access_with_unknown_service_account" {
  command = plan

  variables {
    network_access = [{
      project            = "network-hub"
      private_network_id = "backend"
      service_accounts   = ["does-not-exist"]
    }]
  }

  expect_failures = [cbws_vpc_private_network_iam_member.this["network-hub/default/backend services/vpc.cbws.cloud/roles/shared-network-user does-not-exist"]]
}
