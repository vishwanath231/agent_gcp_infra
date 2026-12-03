variable "project_id" {
  type = string
}

variable "account_id" {
  description = "6-30 characters: the part before @"
  type        = string
}

variable "display_name" {
  type    = string
  default = ""
}

variable "project_roles" {
  description = "Project-level roles to grant (keep this minimal; grant resource-level access where the resource is defined)"
  type        = set(string)
  default     = []
}
