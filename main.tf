locals {
  create_iam = length(var.service_accounts) > 0 || var.ci_oidc != null

  services = setunion(
    var.services,
    local.create_iam ? [var.iam_service] : [],
    var.ci_oidc != null ? [var.sts_service] : [],
  )

  token_role = "services/${var.iam_service}/roles/service-account-token-generate"

  group_bindings = merge([
    for group, roles in var.group_roles : {
      for role in roles : "group:${group} ${role}" => { member = "group:${group}", role = role }
    }
  ]...)

  additional_bindings = merge([
    for role, members in var.additional_members : {
      for member in members : "${member} ${role}" => { member = member, role = role }
    }
  ]...)

  sa_project_bindings = merge([
    for id, sa in var.service_accounts : {
      for role in sa.project_roles : "${id} ${role}" => { account = id, role = role }
    }
  ]...)

  sa_impersonators = merge([
    for id, sa in var.service_accounts : {
      for member in sa.impersonators : "${id} ${member}" => { account = id, member = member }
    }
  ]...)

  network_bindings = merge([
    for n in var.network_access : {
      for id in n.service_accounts : "${n.project}/${n.vpc}/${n.private_network_id} ${n.role} ${id}" => merge(n, { account = id })
    }
  ]...)

  # Provider 1.22 creates a project in `organization` (or the provider's
  # default) and only honours `parent` when it names a folder. The precondition
  # on cbws_project therefore requires `organization` to match an organization
  # parent. Deriving `organization` from `parent` instead would let a
  # parent-only edit change `organization`, which forces replacement of the
  # project.
  parent_organization = var.parent != null && startswith(coalesce(var.parent, "-"), "organizations/") ? trimprefix(var.parent, "organizations/") : null

  ci_providers = var.ci_oidc == null ? {} : var.ci_oidc.providers

  federated_bindings = merge([
    for p_key, p in local.ci_providers : {
      for subject in p.subjects : "${p_key} ${subject}" => { provider = p_key, account = p.service_account, subject = subject }
    }
  ]...)
}

resource "cbws_project" "this" {
  project      = var.project_id
  display_name = coalesce(var.display_name, var.project_id)
  organization = var.organization
  parent       = var.parent

  lifecycle {
    precondition {
      condition     = local.parent_organization == null || local.parent_organization == var.organization
      error_message = "parent names organization ${coalesce(local.parent_organization, "-")}, so organization must be set to the same UUID (it is ${coalesce(var.organization, "unset")}). The provider creates the project in organization, and a project cannot change organization."
    }
  }
}

# Without billing_account, the project inherits the account of its nearest
# folder that has one, or else of its organization.
resource "cbws_project_billing_info" "this" {
  count = var.billing_account == null ? 0 : 1

  project         = cbws_project.this.project
  billing_account = var.billing_account

  lifecycle {
    precondition {
      condition     = var.organization == null || startswith(coalesce(var.billing_account, "-"), "organizations/${coalesce(var.organization, "-")}/")
      error_message = "billing_account must belong to organization ${coalesce(var.organization, "-")}, the organization of the project."
    }
  }
}

resource "cbws_project_service" "this" {
  for_each = local.services

  project = cbws_project.this.project
  service = each.value
}

resource "cbws_project_iam_member" "groups" {
  for_each = local.group_bindings

  project = cbws_project.this.project
  role    = each.value.role
  member  = each.value.member
}

resource "cbws_project_iam_member" "additional" {
  for_each = local.additional_bindings

  project = cbws_project.this.project
  role    = each.value.role
  member  = each.value.member
}

resource "cbws_service_account" "this" {
  for_each = var.service_accounts

  project      = cbws_project.this.project
  account_id   = each.key
  display_name = each.value.display_name

  depends_on = [cbws_project_service.this]
}

resource "cbws_project_iam_member" "service_accounts" {
  for_each = local.sa_project_bindings

  project = cbws_project.this.project
  role    = each.value.role
  member  = "serviceAccount:${cbws_service_account.this[each.value.account].email}"
}

resource "cbws_service_account_iam_member" "impersonators" {
  for_each = local.sa_impersonators

  service_account_id = cbws_service_account.this[each.value.account].name
  role               = local.token_role
  member             = each.value.member
}

resource "cbws_vpc_private_network_iam_member" "this" {
  for_each = local.network_bindings

  project            = each.value.project
  vpc                = each.value.vpc
  private_network_id = each.value.private_network_id
  role               = each.value.role
  member             = "serviceAccount:${try(cbws_service_account.this[each.value.account].email, "unknown")}"

  lifecycle {
    precondition {
      condition     = contains(keys(var.service_accounts), each.value.account)
      error_message = "network_access refers to service account \"${each.value.account}\", which is not in service_accounts."
    }
  }
}

resource "cbws_sts_workload_identity_pool" "this" {
  count = var.ci_oidc == null ? 0 : 1

  project      = cbws_project.this.project
  pool_id      = var.ci_oidc.pool_id
  display_name = var.ci_oidc.display_name

  depends_on = [cbws_project_service.this]
}

resource "cbws_sts_workload_identity_pool_provider" "this" {
  for_each = local.ci_providers

  pool        = cbws_sts_workload_identity_pool.this[0].id
  provider_id = each.key
  issuer_uri  = each.value.issuer_uri
  jwks_json   = each.value.jwks_json

  attribute_mapping {
    subject    = each.value.subject_mapping
    attributes = each.value.attributes
  }

  attribute_condition = each.value.attribute_condition
  allowed_audiences   = each.value.allowed_audiences

  lifecycle {
    precondition {
      condition     = contains(keys(var.service_accounts), each.value.service_account)
      error_message = "ci_oidc provider \"${each.key}\" refers to service account \"${each.value.service_account}\", which is not in service_accounts."
    }
  }
}

# A federated member names the project by its UUID, not its short name, and the
# subject must match the attribute mapping exactly. See the provider guide
# "Running the provider with workload identity".
resource "cbws_service_account_iam_member" "federated" {
  for_each = local.federated_bindings

  service_account_id = try(cbws_service_account.this[each.value.account].name, "unknown")
  role               = local.token_role
  member = join("", [
    "federated:sts.cbws.cloud/projects/${cbws_project.this.unique_id}",
    "/workloadIdentityPools/${cbws_sts_workload_identity_pool.this[0].pool_id}",
    "/subject/${each.value.subject}",
  ])

  depends_on = [cbws_sts_workload_identity_pool_provider.this]
}
