variable "project_id" {
  type = string
}

variable "location" {
  description = "Region of the repository"
  type        = string
}

variable "repository_id" {
  type = string
}

variable "description" {
  type    = string
  default = ""
}

variable "keep_recent" {
  description = "Newest versions of each image that are never deleted"
  type        = number
  default     = 3
}

variable "delete_older_than_days" {
  description = "Other versions are deleted after this many days"
  type        = number
  default     = 30
}
