variable "project_id" {
  type = string
}

variable "display_name" {
  type = string
}

variable "amount" {
  description = "Monthly budget, in currency_code"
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
