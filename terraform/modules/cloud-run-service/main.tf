# Cloud Run service with one or more containers (one ingress container + sidecars on localhost), optional Cloud SQL
# socket (/cloudsql) and Cloud Storage volumes, and optional public access.
locals {
  ingress = [for c in var.containers : c.name if c.port != null]
}

resource "google_cloud_run_v2_service" "this" {
  project             = var.project_id
  name                = var.name
  location            = var.region
  ingress             = "INGRESS_TRAFFIC_ALL"
  deletion_protection = false

  template {
    service_account                  = var.service_account_email
    execution_environment            = "EXECUTION_ENVIRONMENT_GEN2" # Cloud Storage volumes need gen2
    timeout                          = var.request_timeout
    max_instance_request_concurrency = var.concurrency

    scaling {
      min_instance_count = var.min_instances
      max_instance_count = var.max_instances
    }

    dynamic "volumes" {
      for_each = var.cloudsql_connection == null ? [] : [var.cloudsql_connection]
      content {
        name = "cloudsql"
        cloud_sql_instance {
          instances = [volumes.value]
        }
      }
    }

    dynamic "volumes" {
      for_each = var.gcs_volumes
      content {
        name = volumes.key
        gcs {
          bucket        = volumes.value.bucket
          read_only     = volumes.value.read_only
          mount_options = volumes.value.mount_options
        }
      }
    }

    dynamic "containers" {
      for_each = var.containers
      iterator = c
      content {
        name       = c.value.name
        image      = c.value.image
        depends_on = c.value.depends_on

        dynamic "ports" {
          for_each = c.value.port == null ? [] : [c.value.port]
          content {
            container_port = ports.value
          }
        }

        resources {
          limits = {
            cpu    = c.value.cpu
            memory = c.value.memory
          }
          cpu_idle          = !var.cpu_always_on
          startup_cpu_boost = var.startup_cpu_boost
        }

        dynamic "env" {
          for_each = c.value.env
          content {
            name  = env.key
            value = env.value
          }
        }

        dynamic "env" {
          for_each = c.value.secret_env
          content {
            name = env.key
            value_source {
              secret_key_ref {
                secret  = env.value
                version = "latest"
              }
            }
          }
        }

        dynamic "volume_mounts" {
          for_each = c.value.volume_mounts
          content {
            name       = volume_mounts.key
            mount_path = volume_mounts.value
          }
        }

        dynamic "startup_probe" {
          for_each = c.value.startup_probe == null ? [] : [c.value.startup_probe]
          iterator = p
          content {
            initial_delay_seconds = p.value.initial_delay
            period_seconds        = p.value.period
            timeout_seconds       = p.value.timeout
            failure_threshold     = p.value.failure_threshold

            dynamic "http_get" {
              for_each = p.value.http_path == null ? [] : [p.value.http_path]
              content {
                path = http_get.value
                port = p.value.port
              }
            }
            dynamic "tcp_socket" {
              for_each = p.value.http_path == null ? [p.value.port] : []
              content {
                port = tcp_socket.value
              }
            }
          }
        }

        dynamic "liveness_probe" {
          for_each = c.value.liveness_probe == null ? [] : [c.value.liveness_probe]
          iterator = p
          content {
            initial_delay_seconds = p.value.initial_delay
            period_seconds        = p.value.period
            timeout_seconds       = p.value.timeout
            failure_threshold     = p.value.failure_threshold

            http_get {
              path = p.value.http_path
              port = p.value.port
            }
          }
        }
      }
    }
  }

  lifecycle {
    precondition {
      condition     = length(local.ingress) == 1
      error_message = "Exactly one container must set port (the ingress container)."
    }
  }
}

resource "google_cloud_run_v2_service_iam_member" "public" {
  count = var.public ? 1 : 0

  project  = var.project_id
  location = var.region
  name     = google_cloud_run_v2_service.this.name
  role     = "roles/run.invoker"
  member   = "allUsers"
}
