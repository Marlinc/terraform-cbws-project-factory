terraform {
  required_version = ">= 1.5"

  required_providers {
    cbws = {
      source  = "cbws/cbws"
      version = ">= 1.21, < 2.0"
    }
  }
}
