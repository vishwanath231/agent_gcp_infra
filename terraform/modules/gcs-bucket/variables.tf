variable "project_id" {
  type = string
}

variable "name" {
  description = "Globally unique bucket name"
  type        = string
}

variable "location" {
  type = string
}

variable "versioning" {
  type    = bool
  default = true
}

variable "noncurrent_retention_days" {
  description = "Old object versions are deleted after this many days"
  type        = number
  default     = 30
}

variable "soft_delete_days" {
  description = "Days deleted objects stay recoverable (null = Google's default of 7, 0 = off)"
  type        = number
  default     = null
}

variable "force_destroy" {
  description = "Allow Terraform to delete the bucket while it still has objects"
  type        = bool
  default     = false
}

variable "object_users" {
  description = "Static key => member given read/write access to objects (roles/storage.objectUser)"
  type        = map(string)
  default     = {}
}
