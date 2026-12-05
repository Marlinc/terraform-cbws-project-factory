# Unit tests. They run against a mocked provider, so they need no credentials
# and create nothing. Run with: tofu init && tofu test

mock_provider "cbws" {
  mock_resource "cbws_project" {
    defaults = {
      name      = "projects/test-project"
      unique_id = "00000000-0000-0000-0000-000000000001"
    }
  }

  mock_resource "cbws_service_account" {
    defaults = {
      email = "mock@test-project.iam-sa.cbws.xyz"
      name  = "projects/test-project/serviceAccounts/mock@test-project.iam-sa.cbws.xyz"
    }
  }

  mock_resource "cbws_sts_workload_identity_pool" {
    defaults = {
      name = "projects/test-project/workloadIdentityPools/ci"
    }
  }

  mock_resource "cbws_sts_workload_identity_pool_provider" {
    defaults = {
      name = "projects/test-project/workloadIdentityPools/ci/providers/gitlab"
    }
  }
}

variables {
  project_id = "test-project"
}

run "minimal_project_creates_only_the_project" {
  command = apply

  assert {
    condition     = cbws_project.this.project == "test-project"
    error_message = "Project short name not passed through."
  }

  assert {
    condition     = cbws_project.this.display_name == "test-project"
    error_message = "display_name must default to project_id."
  }

  assert {
    condition     = length(cbws_project_service.this) == 0
    error_message = "No services should be enabled when none are requested and no service accounts exist."
  }

  assert {
    condition     = length(cbws_service_account.this) == 0 && length(cbws_sts_workload_identity_pool.this) == 0
    error_message = "A minimal project must not create service accounts or pools."
  }
}

run "project_is_placed_in_folder" {
  command = apply

  variables {
    organization = "00000000-0000-0000-0000-0000000000aa"
    parent       = "folders/00000000-0000-0000-0000-0000000000bb"
  }

  assert {
    condition     = cbws_project.this.parent == "folders/00000000-0000-0000-0000-0000000000bb"
    error_message = "parent must be passed through to the project."
  }

  assert {
    condition     = cbws_project.this.organization == "00000000-0000-0000-0000-0000000000aa"
    error_message = "organization must still be passed through when parent is a folder."
  }
}

run "organization_parent_with_matching_organization" {
  command = apply

  variables {
    organization = "00000000-0000-0000-0000-0000000000cc"
    parent       = "organizations/00000000-0000-0000-0000-0000000000cc"
  }

  assert {
    condition     = cbws_project.this.organization == "00000000-0000-0000-0000-0000000000cc" && cbws_project.this.parent == "organizations/00000000-0000-0000-0000-0000000000cc"
    error_message = "organization and an organization parent must both be passed through unchanged."
  }
}

run "billing_is_inherited_by_default" {
  command = apply

  assert {
    condition     = length(cbws_project_billing_info.this) == 0 && output.billing_account == null
    error_message = "Without billing_account, the project must inherit billing and the module must not set it."
  }
}

run "billing_account_is_set_on_the_project" {
  command = apply

  variables {
    organization    = "00000000-0000-0000-0000-0000000000aa"
    billing_account = "organizations/00000000-0000-0000-0000-0000000000aa/billingAccounts/00000000-0000-0000-0000-0000000000dd"
  }

  assert {
    condition     = cbws_project_billing_info.this[0].project == "test-project"
    error_message = "Billing info must target the module's project."
  }

  assert {
    condition     = output.billing_account == "organizations/00000000-0000-0000-0000-0000000000aa/billingAccounts/00000000-0000-0000-0000-0000000000dd"
    error_message = "The billing_account output must report the account that was set."
  }
}

run "service_accounts_enable_iam_and_start_without_roles" {
  command = apply

  variables {
    services = ["compute.cbws.cloud"]
    service_accounts = {
      "app-runtime" = {}
      "deployer" = {
        project_roles = ["roles/editor", "services/compute.cbws.cloud/roles/image-user"]
        impersonators = ["group:platform@example.com"]
      }
    }
  }

  assert {
    condition     = toset(keys(cbws_project_service.this)) == toset(["compute.cbws.cloud", "iam.cbws.xyz"])
    error_message = "The IAM service must be enabled automatically alongside requested services."
  }

  assert {
    condition     = length(cbws_service_account.this) == 2
    error_message = "Expected two service accounts."
  }

  assert {
    condition     = length([for k, v in cbws_project_iam_member.service_accounts : k if startswith(k, "app-runtime ")]) == 0
    error_message = "A service account without project_roles must get no project roles."
  }

  assert {
    condition     = length(cbws_project_iam_member.service_accounts) == 2
    error_message = "Expected one binding per deployer role."
  }

  assert {
    condition     = cbws_service_account_iam_member.impersonators["deployer group:platform@example.com"].role == "services/iam.cbws.xyz/roles/service-account-token-generate"
    error_message = "Impersonators must get the token-generate role of the IAM service."
  }
}

run "group_roles_expand_to_group_members" {
  command = apply

  variables {
    group_roles = {
      "platform@example.com" = ["roles/owner"]
      "devs@example.com"     = ["roles/viewer", "services/compute.cbws.cloud/roles/image-user"]
    }
  }

  assert {
    condition     = length(cbws_project_iam_member.groups) == 3
    error_message = "Expected one binding per group and role."
  }

  assert {
    condition     = alltrue([for b in cbws_project_iam_member.groups : startswith(b.member, "group:")])
    error_message = "Group bindings must use the group: prefix."
  }
}

run "network_access_grants_service_accounts_on_remote_network" {
  command = apply

  variables {
    service_accounts = { "app-runtime" = {} }
    network_access = [{
      project            = "network-hub"
      private_network_id = "backend"
      service_accounts   = ["app-runtime"]
    }]
  }

  assert {
    condition     = length(cbws_vpc_private_network_iam_member.this) == 1
    error_message = "Expected one network binding."
  }

  assert {
    condition     = one(values(cbws_vpc_private_network_iam_member.this)).vpc == "default" && one(values(cbws_vpc_private_network_iam_member.this)).project == "network-hub"
    error_message = "Network binding must target the remote project and default VPC."
  }

  assert {
    condition     = one(values(cbws_vpc_private_network_iam_member.this)).role == "services/vpc.cbws.cloud/roles/shared-network-user"
    error_message = "Network binding must default to the shared-network-user role."
  }
}

run "ci_oidc_builds_federated_member_from_project_uuid" {
  command = apply

  variables {
    service_accounts = { "deployer" = {} }
    ci_oidc = {
      providers = {
        gitlab = {
          issuer_uri          = "https://gitlab.example.com"
          attribute_condition = "assertion.project_path == 'group/infra' && assertion.ref_protected == 'true'"
          service_account     = "deployer"
          subjects            = ["project_path:group/infra:ref_type:branch:ref:main"]
        }
      }
    }
  }

  assert {
    condition     = cbws_sts_workload_identity_pool_provider.this["gitlab"].jwks_json == null
    error_message = "Without jwks_json, the provider must be left to discover keys from the issuer."
  }

  assert {
    condition     = cbws_sts_workload_identity_pool.this[0].pool_id == "ci"
    error_message = "Pool id must default to ci."
  }

  assert {
    condition = (
      cbws_service_account_iam_member.federated["gitlab project_path:group/infra:ref_type:branch:ref:main"].member ==
      "federated:sts.cbws.cloud/projects/00000000-0000-0000-0000-000000000001/workloadIdentityPools/ci/subject/project_path:group/infra:ref_type:branch:ref:main"
    )
    error_message = "Federated member must use the project UUID, the pool id and the exact subject."
  }

  assert {
    condition     = jsondecode(output.external_account_configs["gitlab"]).audience == "projects/test-project/workloadIdentityPools/ci/providers/gitlab"
    error_message = "External account audience must be the provider resource name."
  }

  assert {
    condition     = contains(keys(cbws_project_service.this), "iam.cbws.xyz")
    error_message = "ci_oidc must enable the IAM service."
  }

  assert {
    condition     = contains(keys(cbws_project_service.this), "sts.cbws.cloud")
    error_message = "ci_oidc must enable the STS service, which holds workload identity pools."
  }
}
