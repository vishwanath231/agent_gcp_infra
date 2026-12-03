variable "project_id" {
  type = string
}

variable "region" {
  type = string
}

variable "name" {
  type = string
}

variable "image" {
  type = string
}

variable "command" {
  description = "Overrides the image ENTRYPOINT"
  type        = list(string)
  default     = null
}

variable "args" {
  type    = list(string)
  default = null
}

variable "service_account_email" {
  type = string
}

variable "env" {
  description = "Plain environment variables"
  type        = map(string)
  default     = {}
}

variable "secret_env" {
  description = "Environment variable => Secret Manager secret id (latest version)"
  type        = map(string)
  default     = {}
}

variable "cloudsql_connection" {
  description = "Cloud SQL connection name to mount at /cloudsql, or null"
  type        = string
  default     = null
}

variable "timeout" {
  type    = string
  default = "600s"
}

variable "max_retries" {
  type    = number
  default = 0
}

variable "cpu" {
  type    = string
  default = "1"
}

variable "memory" {
  type    = string
  default = "512Mi"
}
