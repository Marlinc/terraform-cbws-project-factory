output "project_id" {
  description = "Short name of the project."
  value       = cbws_project.this.project
}

output "project_name" {
  description = "Full resource name of the project, projects/{project}."
  value       = cbws_project.this.name
}

output "project_unique_id" {
  description = "UUID the platform assigned to the project."
  value       = cbws_project.this.unique_id
}

output "billing_account" {
  description = "Billing account the module set on the project, or null when the project inherits one."
  value       = one(cbws_project_billing_info.this[*].billing_account)
}

output "enabled_services" {
  description = "Services the module enabled on the project."
  value       = sort(keys(cbws_project_service.this))
}

output "service_accounts" {
  description = "Created service accounts, keyed by account_id."
  value = {
    for id, sa in cbws_service_account.this : id => {
      email  = sa.email
      name   = sa.name
      member = "serviceAccount:${sa.email}"
    }
  }
}

output "workload_identity_pool" {
  description = "Full resource name of the workload identity pool, or null."
  value       = one(cbws_sts_workload_identity_pool.this[*].name)
}

output "external_account_configs" {
  description = <<-EOT
    External account configuration per ci_oidc provider, as JSON. It holds no secret.
    Commit it to the CI repository and point CBWS_CREDENTIALS at it. The CI job must write
    its ID token to /tmp/cbws-id-token, with the provider's resource name as the audience
    unless allowed_audiences says otherwise.
  EOT
  value = {
    for key, p in cbws_sts_workload_identity_pool_provider.this : key => jsonencode({
      type                          = "external_account"
      audience                      = p.name
      subject_token_type            = "urn:ietf:params:oauth:token-type:jwt"
      service_account_impersonation = try(cbws_service_account.this[local.ci_providers[key].service_account].name, null)
      credential_source = {
        file = "/tmp/cbws-id-token"
      }
    })
  }
}
