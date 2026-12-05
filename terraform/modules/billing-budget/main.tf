# Budget alert on one project. Alerts only: billing is never stopped. E-mails go to the billing account's admins.
# Monthly by default; with start_date and end_date, one fixed period (for a time-boxed deployment).
locals {
  custom = var.start_date != "" && var.end_date != ""
  start  = local.custom ? [for x in split("-", var.start_date) : tonumber(x)] : []
  end    = local.custom ? [for x in split("-", var.end_date) : tonumber(x)] : []
}

data "google_project" "this" {
  project_id = var.project_id
}

resource "google_billing_budget" "this" {
  billing_account = data.google_project.this.billing_account
  display_name    = var.display_name

  budget_filter {
    projects = ["projects/${data.google_project.this.number}"]

    dynamic "custom_period" {
      for_each = local.custom ? [1] : []
      content {
        start_date {
          year  = local.start[0]
          month = local.start[1]
          day   = local.start[2]
        }
        end_date {
          year  = local.end[0]
          month = local.end[1]
          day   = local.end[2]
        }
      }
    }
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
    for_each = var.forecast_alert && !local.custom ? [1] : []
    content {
      threshold_percent = 1.0
      spend_basis       = "FORECASTED_SPEND"
    }
  }
}
