output "instance_name" {
  value = google_sql_database_instance.this.name
}

output "connection_name" {
  description = "<project>:<region>:<instance>, for Cloud Run Cloud SQL volumes"
  value       = google_sql_database_instance.this.connection_name
}

output "socket_dir" {
  description = "Unix socket directory inside Cloud Run containers that mount the instance at /cloudsql"
  value       = "/cloudsql/${google_sql_database_instance.this.connection_name}"
}

output "admin_user" {
  value = google_sql_user.admin.name
}
