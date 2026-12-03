output "repository_url" {
  description = "Image prefix: <region>-docker.pkg.dev/<project>/<repository>"
  value       = "${var.location}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.this.repository_id}"
}
