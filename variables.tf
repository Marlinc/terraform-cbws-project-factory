variable "project_id" {
  description = "Short name of the project. At most 32 characters, unique across the platform. Changing it replaces the project."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,30}[a-z0-9]$", var.project_id))
    error_message = "project_id must be 2 to 32 characters: lower case letters, digits and hyphens, starting with a letter and not ending with a hyphen."
  }
}

variable "display_name" {
  description = "Human-readable name of the project. Defaults to project_id."
  type        = string
  default     = null
}

variable "organization" {
  description = "Organization that owns the project. Defaults to the provider's organization."
  type        = string
  default     = null
}

variable "parent" {
  description = <<-EOT
    Direct parent of the project: "organizations/<uuid>" or "folders/<uuid>".
    Defaults to the organization. A folder must be in the same organization.
    For "organizations/<uuid>", also set organization to the same UUID.
    Changing it moves the project within its organization; it is not recreated.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.parent == null ? true : can(regex("^(organizations|folders)/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.parent))
    error_message = "parent must be \"organizations/<uuid>\" or \"folders/<uuid>\"."
  }
}

variable "billing_account" {
  description = <<-EOT
    Billing account to bill the project against, by full resource name:
    "organizations/<uuid>/billingAccounts/<uuid>", for example cbws_billing_account.x.name.
    It must belong to the organization of the project. Leave unset to inherit the account
    of the nearest folder that has one, or else of the organization.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.billing_account == null ? true : can(regex("^organizations/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/billingAccounts/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.billing_account))
    error_message = "billing_account must be \"organizations/<uuid>/billingAccounts/<uuid>\"."
  }
}

variable "services" {
  description = "Services to enable on the project, by API hostname, for example compute.cbws.cloud. The IAM service is added automatically when the module creates service accounts, and the STS service when ci_oidc is set."
  type        = set(string)
  default     = []
}

variable "iam_service" {
  description = "API hostname of the IAM service. Used to enable it and to build IAM role names."
  type        = string
  default     = "iam.cbws.xyz"
}

variable "sts_service" {
  description = "API hostname of the STS service, which holds workload identity pools. Enabled when ci_oidc is set."
  type        = string
  default     = "sts.cbws.cloud"
}

variable "group_roles" {
  description = <<-EOT
    Project roles for groups, keyed by group email (without the "group:" prefix).
    This is the recommended way to give people access: grant roles to groups, not to individual users.
  EOT
  type        = map(set(string))
  default     = {}

  validation {
    condition     = alltrue([for g in keys(var.group_roles) : can(regex("^[^:\\s]+@[^:\\s]+$", g))])
    error_message = "group_roles keys must be plain group emails, without a \"group:\" prefix."
  }
}

variable "additional_members" {
  description = <<-EOT
    Escape hatch for project roles on principals that are not groups or module-managed service accounts.
    Keyed by role; values are full IAM members, for example "serviceAccount:x@other.iam-sa.cbws.xyz".
  EOT
  type        = map(set(string))
  default     = {}
}

variable "service_accounts" {
  description = <<-EOT
    Service accounts to create, keyed by account_id (6 to 30 characters, RFC 1035).
    Each account starts with no roles. Grant what the workload needs with project_roles.
    impersonators are full IAM members that may generate access tokens for the account.
  EOT
  type = map(object({
    display_name  = optional(string)
    project_roles = optional(set(string), [])
    impersonators = optional(set(string), [])
  }))
  default = {}

  validation {
    condition     = alltrue([for id in keys(var.service_accounts) : can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", id))])
    error_message = "service_accounts keys must be 6 to 30 characters: lower case letters, digits and hyphens, starting with a letter and not ending with a hyphen."
  }
}

variable "network_access" {
  description = <<-EOT
    Grants on private networks in other projects (the equivalent of a shared VPC).
    Each entry gives the listed module-managed service accounts a role on one private network.
  EOT
  type = list(object({
    project            = string
    vpc                = optional(string, "default")
    private_network_id = string
    role               = optional(string, "services/vpc.cbws.cloud/roles/shared-network-user")
    service_accounts   = set(string)
  }))
  default = []
}

variable "ci_oidc" {
  description = <<-EOT
    Optional keyless CI access through workload identity federation.
    Creates one pool with one provider per entry in providers. Each provider lets the listed
    subjects impersonate one module-managed service account.

    attribute_condition is required: without it, every token the issuer signs is accepted,
    which for a shared issuer such as gitlab.com means every project on it.
    Signing keys are discovered from issuer_uri, so they follow key rotation. Set jwks_json
    only for an issuer whose keys cannot be fetched, such as a private Kubernetes API server.
    Stored keys are not discovered, so keep them current yourself.
  EOT
  type = object({
    pool_id      = optional(string, "ci")
    display_name = optional(string, "CI pipelines")
    providers = map(object({
      issuer_uri          = string
      jwks_json           = optional(string)
      attribute_condition = string
      allowed_audiences   = optional(set(string))
      subject_mapping     = optional(string, "assertion.sub")
      attributes          = optional(map(string), {})
      service_account     = string
      subjects            = set(string)
    }))
  })
  default = null

  validation {
    condition     = var.ci_oidc == null ? true : alltrue([for p in values(var.ci_oidc.providers) : trimspace(p.attribute_condition) != ""])
    error_message = "Every ci_oidc provider needs a non-empty attribute_condition."
  }

  validation {
    condition     = var.ci_oidc == null ? true : alltrue([for p in values(var.ci_oidc.providers) : length(p.subjects) > 0])
    error_message = "Every ci_oidc provider needs at least one subject."
  }
}
