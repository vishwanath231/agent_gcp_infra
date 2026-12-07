# Application: 3 Cloud Run jobs (dbinit, migrate, ops-check) and 1 Cloud Run service with 3 containers.
#
#   https://<service>.run.app ──▶ frontend (nginx :8080, the only public port)
#                                    └─ /api ─▶ backend (:8000, localhost) ─▶ litellm gateway (:4000, localhost)
#
# min = max = 1 instance: the backend runs workers + scheduler in-process and the gateway keeps rate-limit counters in
# memory (no Redis), so exactly one copy must run.
#
# CPU billing (var.cpu_always_on):
#   false (default, cheapest) = request-based: CPU only while a request is open. A user with the console open keeps the
#         notifications stream open, so everything runs while someone uses the app. With nobody connected:
#           - Cloud Scheduler "<name_prefix>-tick" calls POST /api/v1/internal/tick every minute; the request holds CPU
#             until one scheduler pass has run and the workers are idle, so every job (lease recovery, approvals/SLA,
#             follow-ups, daily reports, night jobs) and queued tasks keep running;
#           - except JOB-01, the Outlook poll (MAIL_POLL_REQUIRES_PRESENCE=true): it runs only while a console is open
#             and starts again within ~15 s of someone opening the app.
#   true  = CPU always on; background work never pauses, Outlook polled around the clock (~2x the Cloud Run cost).
#
# Nothing here exists until images are pushed: var.image_tag is empty until the first `make build`.

locals {
  deploy = var.image_tag != ""
  # Live profiles (pilot/production) refuse demo data and the shared demo password at start-up: never mount it there.
  live_profile = contains(["pilot", "production"], var.app_env)

  image = {
    frontend = "${local.registry_url}/agent-frontend:${var.image_tag}"
    backend  = "${local.registry_url}/agent-backend:${var.image_tag}"
    gateway  = "${local.registry_url}/litellm-gateway:${var.image_tag}"
    dbinit   = "${local.registry_url}/dbinit:${var.image_tag}"
  }

  sid = module.secrets.secret_ids # secret name => secret id

  # Outlook (MAIL_MODE=outlook): the client secret is passed only when backend_env enables Outlook, so a deployment
  # without a mailbox never needs a version of that secret. Backend, migrate and ops-check load the same profile.
  outlook_enabled    = lower(lookup(var.backend_env, "OUTLOOK_ENABLED", "false")) == "true"
  outlook_secret_env = local.outlook_enabled ? { OUTLOOK_CLIENT_SECRET = local.sid["outlook-client-secret"] } : {}

  backend_env = merge({
    APP_ENV             = var.app_env
    SEED_DEMO_DATA      = tostring(var.seed_demo_data)
    MIGRATE_ON_START    = "false"
    DATA_DIR            = "/data"
    LLM_MODE            = "gateway"
    LITELLM_BASE_URL    = "http://localhost:4000"
    COOKIE_SECURE       = "true"
    CORS_ORIGINS        = "" # same origin: the browser only talks to nginx
    MAIL_MODE           = "simulator"
    ALLOW_EXTERNAL_SEND = "false"
    ERP_MODE            = "fixture"
    # ERP is not applicable (standalone master data); the acknowledgement covers the simulated peer agents
    ALLOW_SIMULATED_INTEGRATIONS = tostring(var.allow_simulated_integrations)
    RUN_WORKERS                  = "true"
    RUN_SCHEDULER                = "true"
    # request-based CPU: poll Outlook only while someone has the console open (header comment)
    MAIL_POLL_REQUIRES_PRESENCE = tostring(!var.cpu_always_on)
    # db-f1-micro allows 25 connections; during a deploy the old and the new revision both hold a pool
    DATABASE_POOL_SIZE    = "4"
    DATABASE_MAX_OVERFLOW = "2"
  }, var.backend_env)

  gateway_env = merge({
    LLM_UPSTREAM                 = "foundry"
    ANTHROPIC_FOUNDRY_RESOURCE   = var.foundry_resource
    CLAUDE_FAST_MODEL            = var.claude_fast_model
    CLAUDE_STANDARD_MODEL        = var.claude_standard_model
    CLAUDE_REASONING_MODEL       = var.claude_reasoning_model
    DISABLE_ADMIN_UI             = "True"
    LITELLM_LOG                  = "INFO"
    JSON_LOGS                    = "True"
    LITELLM_TELEMETRY            = "False"
    LITELLM_LOCAL_MODEL_COST_MAP = "True"
    PRISMA_HIDE_UPDATE_MESSAGE   = "1"
  }, var.gateway_env)
}

# ------------------------------------------------------------------ jobs
# Roles agents_migrator / agents_app / agents_readonly / litellm_gateway, the databases and schema litellm.
# Idempotent: a re-run only re-applies passwords and grants.
module "job_dbinit" {
  source = "../../modules/cloud-run-job"
  count  = local.deploy ? 1 : 0

  project_id            = var.project_id
  region                = var.region
  name                  = "${var.name_prefix}-dbinit"
  image                 = local.image.dbinit
  service_account_email = module.sa_jobs.email
  cloudsql_connection   = module.database.connection_name
  env = {
    PGHOST      = module.database.socket_dir
    PGUSER      = module.database.admin_user
    APP_DB_NAME = local.app_db
  }
  secret_env = {
    PGPASSWORD           = local.sid["db-admin-password"]
    DB_MIGRATOR_PASSWORD = local.sid["db-migrator-password"]
    DB_APP_PASSWORD      = local.sid["db-app-password"]
    DB_READONLY_PASSWORD = local.sid["db-readonly-password"]
    LITELLM_DB_PASSWORD  = local.sid["litellm-db-password"]
  }

  depends_on = [module.secrets, module.sa_jobs]
}

# alembic upgrade head as agents_migrator; runs before every service deploy (make release)
module "job_migrate" {
  source = "../../modules/cloud-run-job"
  count  = local.deploy ? 1 : 0

  project_id            = var.project_id
  region                = var.region
  name                  = "${var.name_prefix}-migrate"
  image                 = local.image.backend
  command               = ["python", "-m", "app.migrate"]
  timeout               = "900s"
  memory                = "1Gi"
  service_account_email = module.sa_jobs.email
  cloudsql_connection   = module.database.connection_name
  # The migrate command loads the same validated profile as the API (a live profile refuses to run on incomplete
  # settings), so the job gets the backend's non-secret profile and the secrets that profile requires. It uses only
  # MIGRATION_DATABASE_URL; the agent keys are present for the configuration check alone.
  env = merge(local.backend_env, { DATA_DIR = "/tmp/data" })
  secret_env = merge({
    SECRET_KEY                  = local.sid["secret-key"]
    DATABASE_URL                = local.sid["database-url"]
    MIGRATION_DATABASE_URL      = local.sid["migration-database-url"]
    LITELLM_SALES_API_KEY       = local.sid["litellm-sales-key"]
    LITELLM_PROCUREMENT_API_KEY = local.sid["litellm-procurement-key"]
  }, local.outlook_secret_env)

  depends_on = [module.secrets, module.sa_jobs]
}

# Daily operations check (read-only): python -m app.platform.ops check. The gateway readiness probe is skipped because
# the gateway listens only on the service's localhost; every database signal still runs (queue, leases, scheduler
# heartbeat, audit chain, external actions, master data). Exit 1 (warnings) or 2 (critical) fails the execution, which
# is what the alert policy below watches. It runs as the service's identity: application secrets only, no admin ones.
module "job_ops_check" {
  source = "../../modules/cloud-run-job"
  count  = local.deploy ? 1 : 0

  project_id            = var.project_id
  region                = var.region
  name                  = "${var.name_prefix}-ops-check"
  image                 = local.image.backend
  command               = ["python", "-m", "app.platform.ops", "check", "--no-gateway"]
  timeout               = "300s"
  max_retries           = 0 # a failed check is a result, not a glitch to retry
  memory                = "1Gi"
  service_account_email = module.sa_run.email
  cloudsql_connection   = module.database.connection_name
  env                   = merge(local.backend_env, { DATA_DIR = "/tmp/data" })
  secret_env = merge({
    SECRET_KEY                  = local.sid["secret-key"]
    DATABASE_URL                = local.sid["database-url"]
    LITELLM_SALES_API_KEY       = local.sid["litellm-sales-key"]
    LITELLM_PROCUREMENT_API_KEY = local.sid["litellm-procurement-key"]
  }, local.outlook_secret_env)

  depends_on = [module.secrets, module.sa_run]
}

resource "google_cloud_run_v2_job_iam_member" "ops_check_scheduler" {
  count    = local.deploy ? 1 : 0
  project  = var.project_id
  location = var.region
  name     = module.job_ops_check[0].name
  role     = "roles/run.invoker" # run.jobs.run on this job only (no overrides)
  member   = module.sa_scheduler.member
}

resource "google_cloud_scheduler_job" "ops_check" {
  count            = local.deploy ? 1 : 0
  project          = var.project_id
  region           = var.region
  name             = "${var.name_prefix}-ops-check"
  description      = "Daily operations check (Cloud Run job ${var.name_prefix}-ops-check)"
  schedule         = var.ops_check_schedule
  time_zone        = "Asia/Kolkata"
  attempt_deadline = "60s" # starting the job, not waiting for it

  retry_config {
    retry_count = 0
  }

  http_target {
    http_method = "POST"
    uri         = "https://run.googleapis.com/v2/projects/${var.project_id}/locations/${var.region}/jobs/${module.job_ops_check[0].name}:run"
    oauth_token {
      service_account_email = module.sa_scheduler.email
      scope                 = "https://www.googleapis.com/auth/cloud-platform"
    }
  }

  depends_on = [google_cloud_run_v2_job_iam_member.ops_check_scheduler]
}

# Optional e-mail when an ops-check execution fails (alerts found, or the check could not run)
resource "google_monitoring_notification_channel" "ops" {
  count        = var.alert_email != "" ? 1 : 0
  project      = var.project_id
  display_name = "${var.name_prefix} operations"
  type         = "email"
  labels       = { email_address = var.alert_email }

  depends_on = [module.services]
}

resource "google_monitoring_alert_policy" "ops_check_failed" {
  count                 = local.deploy && var.alert_email != "" ? 1 : 0
  project               = var.project_id
  display_name          = "${var.name_prefix}: daily ops check reported alerts"
  combiner              = "OR"
  notification_channels = [google_monitoring_notification_channel.ops[0].id]

  conditions {
    display_name = "ops-check execution failed"
    condition_threshold {
      filter          = "resource.type = \"cloud_run_job\" AND resource.labels.job_name = \"${module.job_ops_check[0].name}\" AND metric.type = \"run.googleapis.com/job/completed_execution_count\" AND metric.labels.result = \"failed\""
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "0s"
      aggregations {
        alignment_period   = "300s"
        per_series_aligner = "ALIGN_SUM"
      }
    }
  }

  alert_strategy {
    auto_close = "86400s"
  }

  documentation {
    mime_type = "text/markdown"
    content   = "The daily `python -m app.platform.ops check --no-gateway` exited 1 (warnings) or 2 (critical), or could not run. The first lines of the execution log list each alert code and message. Runbook: agent-backend `docs/operations/monitoring-and-alerts.md`."
  }
}

# ------------------------------------------------------------------ service
module "app" {
  source = "../../modules/cloud-run-service"
  count  = local.deploy ? 1 : 0

  project_id            = var.project_id
  region                = var.region
  name                  = var.name_prefix
  service_account_email = module.sa_run.email
  public                = true # the console has its own login; only nginx is reachable
  min_instances         = 1
  max_instances         = 1
  request_timeout       = "3600s" # the notifications stream (SSE) stays open up to 1 h
  cpu_always_on         = var.cpu_always_on
  startup_cpu_boost     = var.startup_cpu_boost
  cloudsql_connection   = module.database.connection_name
  gcs_volumes = {
    data = {
      bucket        = module.data_bucket.name
      mount_options = ["uid=${local.backend_uid}", "gid=${local.backend_uid}"]
    }
  }

  containers = [
    {
      name       = "frontend"
      image      = local.image.frontend
      port       = 8080
      cpu        = var.frontend_resources.cpu
      memory     = var.frontend_resources.memory
      depends_on = ["backend"]
      env        = { API_UPSTREAM = "http://localhost:8000" }
      startup_probe = {
        port              = 8080
        period            = 5
        failure_threshold = 12
      }
    },
    {
      name          = "backend"
      image         = local.image.backend
      cpu           = var.backend_resources.cpu
      memory        = var.backend_resources.memory
      env           = local.backend_env
      volume_mounts = { cloudsql = "/cloudsql", data = "/data" }
      secret_env = merge({
        SECRET_KEY                  = local.sid["secret-key"]
        DATABASE_URL                = local.sid["database-url"]
        METRICS_TOKEN               = local.sid["metrics-token"]
        TICK_TOKEN                  = local.sid["tick-token"]
        LITELLM_SALES_API_KEY       = local.sid["litellm-sales-key"]
        LITELLM_PROCUREMENT_API_KEY = local.sid["litellm-procurement-key"]
      }, local.live_profile ? {} : { DEMO_PASSWORD = local.sid["demo-password"] }, local.outlook_secret_env)
      startup_probe = {
        port              = 8000
        http_path         = "/readyz"
        initial_delay     = 5
        period            = 5
        failure_threshold = 36 # up to ~3 min
      }
      liveness_probe = {
        port      = 8000
        http_path = "/healthz"
      }
    },
    {
      name          = "litellm"
      image         = local.image.gateway
      cpu           = var.gateway_resources.cpu
      memory        = var.gateway_resources.memory
      env           = local.gateway_env
      volume_mounts = { cloudsql = "/cloudsql" }
      secret_env = {
        ANTHROPIC_FOUNDRY_API_KEY = local.sid["foundry-api-key"]
        LITELLM_MASTER_KEY        = local.sid["litellm-master-key"]
        LITELLM_DB_PASSWORD       = local.sid["litellm-db-password"]
        LITELLM_DATABASE_URL      = local.sid["litellm-database-url"]
        # provisioning (keys.yaml) registers these two values as the agents' virtual keys
        LITELLM_SALES_API_KEY       = local.sid["litellm-sales-key"]
        LITELLM_PROCUREMENT_API_KEY = local.sid["litellm-procurement-key"]
      }
      # :4001 opens only after the proxy is up AND the agent keys are provisioned (docker/litellm-cloudrun.sh),
      # so both happen during start-up, while the instance always has CPU.
      startup_probe = {
        port              = 4001
        initial_delay     = 10
        period            = 10
        failure_threshold = 30
      }
    },
  ]

  depends_on = [module.secrets, module.sa_run, module.data_bucket]
}

# ------------------------------------------------------------------ tick (request-based CPU only)
# Every minute: gives the in-process scheduler and workers CPU while nobody is connected (header comment). The token
# only lets the caller start a scheduler pass early; it is also visible in this job's configuration to anyone who may
# read Cloud Scheduler jobs in the project.
resource "google_cloud_scheduler_job" "app_tick" {
  count            = local.deploy && !var.cpu_always_on ? 1 : 0
  project          = var.project_id
  region           = var.region
  name             = "${var.name_prefix}-tick"
  description      = "Scheduler pass + queued tasks while nobody is connected (request-based CPU)"
  schedule         = "* * * * *"
  time_zone        = "Asia/Kolkata"
  attempt_deadline = "270s" # the tick holds at most TICK_MAX_S = 240 s

  retry_config {
    retry_count = 0 # the next minute's tick is the retry
  }

  http_target {
    http_method = "POST"
    uri         = "${module.app[0].uri}/api/v1/internal/tick"
    body        = base64encode("{}")
    headers = {
      "Content-Type" = "application/json"
      "X-Tick-Token" = local.pw["tick-token"]
    }
  }

  depends_on = [module.app]
}
