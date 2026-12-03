variable "project_id" {
  description = "Project to enable the APIs in"
  type        = string
}

variable "services" {
  description = "APIs to enable, e.g. run.googleapis.com"
  type        = set(string)
}
