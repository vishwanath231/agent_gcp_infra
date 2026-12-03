output "name" {
  value = google_cloud_run_v2_service.this.name
}

output "uri" {
  description = "Public https://<service>-<hash>.<region>.run.app URL"
  value       = google_cloud_run_v2_service.this.uri
}
