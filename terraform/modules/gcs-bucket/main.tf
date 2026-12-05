# Private bucket: uniform access, public access prevented, optional versioning with cleanup of old versions.
resource "google_storage_bucket" "this" {
  project                     = var.project_id
  name                        = var.name
  location                    = var.location
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = var.force_destroy

  versioning {
    enabled = var.versioning
  }

  # null = Google's default (deleted objects recoverable for 7 days, and billed); 0 = deletion is immediate
  dynamic "soft_delete_policy" {
    for_each = var.soft_delete_days == null ? [] : [1]
    content {
      retention_duration_seconds = var.soft_delete_days * 86400
    }
  }

  dynamic "lifecycle_rule" {
    for_each = var.versioning ? [1] : []
    content {
      condition {
        days_since_noncurrent_time = var.noncurrent_retention_days
      }
      action {
        type = "Delete"
      }
    }
  }
}

resource "google_storage_bucket_iam_member" "object_users" {
  for_each = var.object_users

  bucket = google_storage_bucket.this.name
  role   = "roles/storage.objectUser"
  member = each.value
}
