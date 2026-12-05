variable "project_id" {
  type = string
}

variable "region" {
  type = string
}

variable "name" {
  type = string
}

variable "database_version" {
  type    = string
  default = "POSTGRES_18"
}

variable "edition" {
  description = "ENTERPRISE (shared-core and db-custom tiers) or ENTERPRISE_PLUS"
  type        = string
  default     = "ENTERPRISE"
}

variable "tier" {
  description = "Machine type, e.g. db-f1-micro (shared, 25 connections), db-g1-small (shared, 50), db-custom-1-3840"
  type        = string
}

variable "availability_type" {
  description = "ZONAL or REGIONAL (high availability, about 2x the price)"
  type        = string
  default     = "ZONAL"
}

variable "disk_type" {
  type    = string
  default = "PD_SSD"
}

variable "disk_size_gb" {
  description = "Initial size; grows automatically"
  type        = number
  default     = 10
}

variable "backups_enabled" {
  description = "Automated daily backups. false = none at all (point-in-time recovery is then off too)"
  type        = bool
  default     = true
}

variable "final_backup_enabled" {
  description = "Take a backup when the instance is deleted"
  type        = bool
  default     = false
}

variable "final_backup_retention_days" {
  description = "Days a final backup is kept (only when final_backup_enabled)"
  type        = number
  default     = 30
}

variable "pitr_enabled" {
  description = "Point-in-time recovery (keeps 7 days of transaction logs)"
  type        = bool
  default     = false
}

variable "backups_retained" {
  description = "Number of daily backups kept"
  type        = number
  default     = 7
}

variable "backup_start_time" {
  description = "HH:MM in UTC"
  type        = string
  default     = "20:30"
}

variable "maintenance_window" {
  description = "day: 1 = Monday ... 7 = Sunday; hour in UTC"
  type        = object({ day = number, hour = number })
  default     = { day = 7, hour = 21 }
}

variable "deletion_protection" {
  description = "Blocks deleting the instance in Terraform and in the API"
  type        = bool
  default     = true
}

variable "admin_user" {
  type = string
}

variable "admin_password" {
  type      = string
  sensitive = true
}
