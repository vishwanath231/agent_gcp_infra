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

    # backups_enabled = false: no automated backups, no point-in-time recovery (it needs backups), nothing retained.
    backup_configuration {
      enabled                        = var.backups_enabled
      start_time                     = var.backups_enabled ? var.backup_start_time : null
      point_in_time_recovery_enabled = var.backups_enabled && var.pitr_enabled
      transaction_log_retention_days = var.backups_enabled && var.pitr_enabled ? 7 : null
      dynamic "backup_retention_settings" {
        for_each = var.backups_enabled ? [1] : []
        content {
          retained_backups = var.backups_retained
        }
      }
    }

    # Backup taken when the instance is deleted: off unless asked for.
    final_backup_config {
      enabled        = var.final_backup_enabled
      retention_days = var.final_backup_enabled ? var.final_backup_retention_days : null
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
