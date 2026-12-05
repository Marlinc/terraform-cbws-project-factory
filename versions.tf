terraform {
  required_version = ">= 1.5"

  required_providers {
    cbws = {
      # In Terraform this is the same provider as "cbws/cbws". In OpenTofu,
      # "cbws/cbws" means registry.opentofu.org/cbws/cbws, which does not
      # exist, so the full address is what makes the module work there.
      source  = "registry.terraform.io/cbws/cbws"
      version = ">= 1.23, < 2.0"
    }
  }
}
