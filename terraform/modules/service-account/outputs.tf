output "email" {
  value = google_service_account.this.email
}

output "member" {
  description = "serviceAccount:<email>, for IAM bindings"
  value       = google_service_account.this.member
}
