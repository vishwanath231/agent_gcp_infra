# Cloud SQL for PostgreSQL without a VPC: public IP with NO authorized networks, so the only way in is the Cloud SQL
# connector (IAM-checked, encrypted), which Cloud Run mounts as a unix socket under /cloudsql/<connection name>.
resource "google_sql_database_instance" "this" {
  project             = var.project_id
  name                = var.name
  region              = var.region
  database_version    = var.database_version
  deletion_protection = var.deletion_protection

  settings {
    edition                     = var.edition
    tier                        = var.tier
    availability_type           = var.availability_type
    disk_type                   = var.disk_type
    disk_size                   = var.disk_size_gb
    disk_autoresize             = true
    deletion_protection_enabled = var.deletion_protection

    ip_configuration {
      ipv4_enabled = true
      ssl_mode     = "ENCRYPTED_ONLY"
    }

    backup_configuration {
      enabled                        = true
      start_time                     = var.backup_start_time
      point_in_time_recovery_enabled = var.pitr_enabled
      transaction_log_retention_days = var.pitr_enabled ? 7 : null
      backup_retention_settings {
        retained_backups = var.backups_retained
      }
    }

    maintenance_window {
      day  = var.maintenance_window.day
      hour = var.maintenance_window.hour
    }

    insights_config {
      query_insights_enabled = true
    }
  }
}

# Server administrator (member of cloudsqlsuperuser). Give its password only to set-up jobs, never to the application.
resource "google_sql_user" "admin" {
  project  = var.project_id
  instance = google_sql_database_instance.this.name
  name     = var.admin_user
  password = var.admin_password
}
