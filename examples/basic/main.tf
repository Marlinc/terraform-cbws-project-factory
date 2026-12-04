# A project for one application team: people get access through groups, and
# the workload runs as its own service account with only the roles it needs.

terraform {
  required_providers {
    cbws = {
      source = "cbws/cbws"
    }
  }
}

provider "cbws" {}

module "project" {
  source = "../.."

  project_id   = "shop-prod"
  display_name = "Shop (production)"

  services = ["compute.cbws.cloud", "k8s.cbws.cloud"]

  group_roles = {
    "shop-admins@example.com" = ["roles/owner"]
    "shop-devs@example.com"   = ["roles/viewer"]
  }

  service_accounts = {
    "shop-runtime" = {
      display_name  = "Shop runtime"
      project_roles = ["services/compute.cbws.cloud/roles/image-user"]
    }
  }

  # Let the workload attach to a network that the platform team owns.
  network_access = [{
    project            = "network-hub"
    private_network_id = "shop-backend"
    service_accounts   = ["shop-runtime"]
  }]
}

output "service_accounts" {
  value = module.project.service_accounts
}
