terraform {
  required_version = ">= 1.9"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.20, < 8.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Bucket and prefix come from `make init` (-backend-config); the bucket is created by `make bootstrap`.
  backend "gcs" {}
}

provider "google" {
  project = var.project_id
  region  = var.region

  # The Billing Budgets API needs a quota project when called with user credentials.
  billing_project       = var.project_id
  user_project_override = true
}
