# Budget alert on one project. Alerts only: billing is never stopped. E-mails go to the billing account's admins.
data "google_project" "this" {
  project_id = var.project_id
}

resource "google_billing_budget" "this" {
  billing_account = data.google_project.this.billing_account
  display_name    = var.display_name

  budget_filter {
    projects = ["projects/${data.google_project.this.number}"]
  }

  amount {
    specified_amount {
      currency_code = var.currency_code
      units         = tostring(var.amount)
    }
  }

  dynamic "threshold_rules" {
    for_each = var.thresholds
    content {
      threshold_percent = threshold_rules.value
    }
  }

  dynamic "threshold_rules" {
    for_each = var.forecast_alert ? [1] : []
    content {
      threshold_percent = 1.0
      spend_basis       = "FORECASTED_SPEND"
    }
  }
}
