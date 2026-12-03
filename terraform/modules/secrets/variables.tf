variable "project_id" {
  type = string
}

variable "prefix" {
  description = "Secret ids become <prefix>-<name>"
  type        = string
}

variable "location" {
  description = "Single region the secrets are replicated in"
  type        = string
}

variable "value_names" {
  description = "Names of the secrets in var.values (listed separately: for_each cannot use sensitive values)"
  type        = set(string)
}

variable "values" {
  description = "Secret name => value"
  type        = map(string)
  sensitive   = true
}

variable "manual_names" {
  description = "Secrets created without a value; add it with gcloud secrets versions add"
  type        = set(string)
  default     = []
}

variable "identities" {
  description = "Identity key => IAM member (e.g. serviceAccount:x@p.iam.gserviceaccount.com)"
  type        = map(string)
  default     = {}
}

variable "accessors" {
  description = "Secret name => identity keys (from var.identities) that may read it"
  type        = map(set(string))
  default     = {}

  validation {
    condition     = alltrue([for s in keys(var.accessors) : contains(concat(tolist(var.value_names), tolist(var.manual_names)), s)])
    error_message = "Every key of accessors must be a secret listed in value_names or manual_names."
  }

  validation {
    condition     = alltrue([for ids in values(var.accessors) : alltrue([for id in ids : contains(keys(var.identities), id)])])
    error_message = "accessors may only name identity keys defined in identities."
  }
}
