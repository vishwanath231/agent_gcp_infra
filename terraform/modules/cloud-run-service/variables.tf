variable "project_id" {
  type = string
}

variable "region" {
  type = string
}

variable "name" {
  type = string
}

variable "service_account_email" {
  type = string
}

variable "public" {
  description = "Allow unauthenticated access (the application does its own login)"
  type        = bool
  default     = false
}

variable "min_instances" {
  type    = number
  default = 0
}

variable "max_instances" {
  type    = number
  default = 1
}

variable "startup_cpu_boost" {
  description = "Extra CPU while containers start (every container gets it, in proportion to its CPU limit)"
  type        = bool
  default     = false
}

variable "concurrency" {
  type    = number
  default = 80
}

variable "request_timeout" {
  description = "Longest request, up to 3600s (long-lived streams)"
  type        = string
  default     = "300s"
}

variable "cpu_always_on" {
  description = "true = instance-based billing (CPU also outside requests); false = request-based billing"
  type        = bool
  default     = false
}

variable "cloudsql_connection" {
  description = "Cloud SQL connection name; mounted as volume \"cloudsql\" (mount it at /cloudsql)"
  type        = string
  default     = null
}

variable "gcs_volumes" {
  description = "Volume name => Cloud Storage bucket to mount"
  type = map(object({
    bucket        = string
    read_only     = optional(bool, false)
    mount_options = optional(list(string), [])
  }))
  default = {}
}

variable "containers" {
  description = "Containers of the instance. Exactly one sets port (ingress); the others reach each other on localhost."
  type = list(object({
    name          = string
    image         = string
    port          = optional(number)
    cpu           = optional(string, "1")
    memory        = optional(string, "512Mi")
    env           = optional(map(string), {})
    secret_env    = optional(map(string), {}) # env var => secret id
    depends_on    = optional(list(string), [])
    volume_mounts = optional(map(string), {}) # volume name => mount path
    startup_probe = optional(object({
      port              = number
      http_path         = optional(string) # null = TCP probe
      initial_delay     = optional(number, 0)
      period            = optional(number, 10)
      timeout           = optional(number, 4)
      failure_threshold = optional(number, 3)
    }))
    liveness_probe = optional(object({
      port              = number
      http_path         = string
      initial_delay     = optional(number, 0)
      period            = optional(number, 30)
      timeout           = optional(number, 5)
      failure_threshold = optional(number, 3)
    }))
  }))
}
