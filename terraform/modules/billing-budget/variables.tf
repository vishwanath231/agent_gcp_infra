variable "project_id" {
  type = string
}

variable "display_name" {
  type = string
}

variable "amount" {
  description = "Budget for each calendar month, or for the whole custom period when start_date and end_date are set, in currency_code"
  type        = number
}

variable "currency_code" {
  description = "Must be the billing account's currency"
  type        = string
}

variable "thresholds" {
  description = "Fractions of the budget (actual spend) that send an alert"
  type        = list(number)
  default     = [0.5, 0.9, 1.0]
}

variable "forecast_alert" {
  description = "Also alert when the month's forecast reaches 100%"
  type        = bool
  default     = true
}

variable "start_date" {
  description = "YYYY-MM-DD: with end_date, one fixed budget period instead of a monthly budget (actual-spend alerts only; Google offers no forecast alert on a custom period)"
  type        = string
  default     = ""
  validation {
    condition     = can(regex("^([0-9]{4}-[0-9]{2}-[0-9]{2})?$", var.start_date))
    error_message = "start_date must be YYYY-MM-DD or empty."
  }
}

variable "end_date" {
  description = "YYYY-MM-DD, last day of the custom period (inclusive)"
  type        = string
  default     = ""
  validation {
    condition     = can(regex("^([0-9]{4}-[0-9]{2}-[0-9]{2})?$", var.end_date))
    error_message = "end_date must be YYYY-MM-DD or empty."
  }
}
