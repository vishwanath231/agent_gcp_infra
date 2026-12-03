output "secret_ids" {
  description = "Secret name => secret id (for Cloud Run secret environment variables)"
  value       = { for k, s in google_secret_manager_secret.this : k => s.secret_id }
}
