# Public demo (owner decision 06-Dec-2026): a second, isolated copy of the console for showing the application.
# Production stays password-only and refuses demo sign-in; this copy runs APP_ENV=demo, where the backend allows it.
#
#   https://<name_prefix>-demo-<hash>.run.app ──▶ frontend (nginx :8080) ─▶ backend (:8000, APP_ENV=demo)
#
# Every visitor is signed in as var.demo_login_email without a password, so this copy holds nothing of value and reaches
# nothing outside itself:
#   - its OWN Cloud SQL instance. The application's role names (agents_app, agents_readonly, ...) are fixed in its
#     migrations and PostgreSQL roles belong to the whole instance: a demo database on the production instance would
#     share the production roles, and the demo dbinit job (ALTER ROLE ... PASSWORD) would reset their passwords;
#   - its own bucket, service accounts and secrets (prefix <name_prefix>-demo-). The demo identities can read no
#     production secret (Foundry key, Outlook client secret, production database URLs or passwords);
#   - seeded demo users and Chapter 13 fixture data only (SEED_DEMO_DATA), LLM_MODE=mock (no gateway container, no model
#     spend), the mail simulator only (Outlook off, external sending off);
#   - request-based CPU, at most one instance, var.demo_min_instances (default 0: scales to zero when idle).
# Same images as production (var.image_tag). Nothing here exists unless var.demo_enabled. Runbook: make demo-up.

locals {
  demo        = var.demo_enabled
  demo_deploy = var.demo_enabled && local.deploy
  demo_prefix = "${var.name_prefix}-demo"

  demo_passwords = local.demo ? toset([
    "secret-key",
    "db-admin-password",
    "db-migrator-password",
    "db-app-password",
    "db-readonly-password",
    "litellm-db-password", # dbinit always creates the gateway role; the demo runs no gateway
    "demo-password",       # the seeded users' password (the demo account itself needs none)
  ]) : toset([])
  demo_pw   = { for k, v in random_password.demo : k => v.result }
  demo_sock = local.demo ? module.demo_database[0].socket_dir : ""
  demo_sid  = local.demo ? module.demo_secrets[0].secret_ids : {}

  demo_backend_env = {
    APP_ENV               = "demo"
    SEED_DEMO_DATA        = "true"
    DEMO_LOGIN_EMAIL      = var.demo_login_email
    MIGRATE_ON_START      = "false"
    DATA_DIR              = "/data"
    LLM_MODE              = "mock"
    COOKIE_SECURE         = "true"
    CORS_ORIGINS          = ""
    MAIL_MODE             = "simulator"
    ALLOW_EXTERNAL_SEND   = "false"
    OUTLOOK_ENABLED       = "false"
    ERP_MODE              = "fixture"
    RUN_WORKERS           = "true"
    RUN_SCHEDULER         = "true"
    DATABASE_POOL_SIZE    = "4"
    DATABASE_MAX_OVERFLOW = "2"
  }
}

# ------------------------------------------------------------------ identities (no access to production secrets)
module "demo_sa_run" {
  source        = "../../modules/service-account"
  count         = local.demo ? 1 : 0
  project_id    = var.project_id
  account_id    = "${local.demo_prefix}-run"
  display_name  = "Public demo: Cloud Run service (frontend + backend)"
  project_roles = ["roles/cloudsql.client"] # connecting still needs a database password: the demo has only its own

  depends_on = [module.services]
}

module "demo_sa_jobs" {
  source        = "../../modules/service-account"
  count         = local.demo ? 1 : 0
  project_id    = var.project_id
  account_id    = "${local.demo_prefix}-jobs"
  display_name  = "Public demo: Cloud Run jobs (dbinit, migrate)"
  project_roles = ["roles/cloudsql.client"]

  depends_on = [module.services]
}

# ------------------------------------------------------------------ data (fixture data only, disposable)
module "demo_database" {
  source              = "../../modules/cloud-sql-postgres"
  count               = local.demo ? 1 : 0
  project_id          = var.project_id
  region              = var.region
  name                = "${local.demo_prefix}-pg"
  database_version    = var.db_version
  tier                = var.demo_db_tier
  backups_enabled     = false
  pitr_enabled        = false
  deletion_protection = false
  admin_user          = local.db_admin
  admin_password      = local.demo_pw["db-admin-password"]

  depends_on = [module.services]
}

module "demo_data_bucket" {
  source           = "../../modules/gcs-bucket"
  count            = local.demo ? 1 : 0
  project_id       = var.project_id
  name             = "${var.project_id}-${local.demo_prefix}-data"
  location         = var.region
  versioning       = false
  soft_delete_days = 0
  force_destroy    = true
  object_users     = { run = module.demo_sa_run[0].member }

  depends_on = [module.services]
}

# ------------------------------------------------------------------ secrets (prefix <name_prefix>-demo-)
resource "random_password" "demo" {
  for_each = local.demo_passwords
  length   = 40
  special  = false
}

module "demo_secrets" {
  source      = "../../modules/secrets"
  count       = local.demo ? 1 : 0
  project_id  = var.project_id
  prefix      = local.demo_prefix
  location    = var.region
  value_names = setunion(local.demo_passwords, toset(["database-url", "migration-database-url"]))
  values = merge(local.demo_pw, {
    "database-url"           = "postgresql+psycopg://agents_app:${local.demo_pw["db-app-password"]}@/${local.app_db}?host=${local.demo_sock}"
    "migration-database-url" = "postgresql+psycopg://agents_migrator:${local.demo_pw["db-migrator-password"]}@/${local.app_db}?host=${local.demo_sock}"
  })

  identities = {
    run  = module.demo_sa_run[0].member
    jobs = module.demo_sa_jobs[0].member
  }

  accessors = {
    "secret-key"             = ["run", "jobs"]
    "database-url"           = ["run", "jobs"]
    "demo-password"          = ["run"]
    "db-admin-password"      = ["jobs"]
    "db-migrator-password"   = ["jobs"]
    "db-app-password"        = ["jobs"]
    "db-readonly-password"   = ["jobs"]
    "litellm-db-password"    = ["jobs"]
    "migration-database-url" = ["jobs"]
  }

  depends_on = [module.services]
}

# ------------------------------------------------------------------ jobs (run by make demo-up and make release)
module "demo_job_dbinit" {
  source = "../../modules/cloud-run-job"
  count  = local.demo_deploy ? 1 : 0

  project_id            = var.project_id
  region                = var.region
  name                  = "${local.demo_prefix}-dbinit"
  image                 = local.image.dbinit
  service_account_email = module.demo_sa_jobs[0].email
  cloudsql_connection   = module.demo_database[0].connection_name
  env = {
    PGHOST      = module.demo_database[0].socket_dir
    PGUSER      = module.demo_database[0].admin_user
    APP_DB_NAME = local.app_db
  }
  secret_env = {
    PGPASSWORD           = local.demo_sid["db-admin-password"]
    DB_MIGRATOR_PASSWORD = local.demo_sid["db-migrator-password"]
    DB_APP_PASSWORD      = local.demo_sid["db-app-password"]
    DB_READONLY_PASSWORD = local.demo_sid["db-readonly-password"]
    LITELLM_DB_PASSWORD  = local.demo_sid["litellm-db-password"]
  }

  depends_on = [module.demo_secrets, module.demo_sa_jobs]
}

module "demo_job_migrate" {
  source = "../../modules/cloud-run-job"
  count  = local.demo_deploy ? 1 : 0

  project_id            = var.project_id
  region                = var.region
  name                  = "${local.demo_prefix}-migrate"
  image                 = local.image.backend
  command               = ["python", "-m", "app.migrate"]
  timeout               = "900s"
  memory                = "1Gi"
  service_account_email = module.demo_sa_jobs[0].email
  cloudsql_connection   = module.demo_database[0].connection_name
  env                   = merge(local.demo_backend_env, { DATA_DIR = "/tmp/data" })
  secret_env = {
    SECRET_KEY             = local.demo_sid["secret-key"]
    DATABASE_URL           = local.demo_sid["database-url"]
    MIGRATION_DATABASE_URL = local.demo_sid["migration-database-url"]
  }

  depends_on = [module.demo_secrets, module.demo_sa_jobs]
}

# ------------------------------------------------------------------ service
module "demo_app" {
  source = "../../modules/cloud-run-service"
  count  = local.demo_deploy ? 1 : 0

  project_id            = var.project_id
  region                = var.region
  name                  = local.demo_prefix
  service_account_email = module.demo_sa_run[0].email
  public                = true
  min_instances         = var.demo_min_instances
  max_instances         = 1 # workers + scheduler run in-process: exactly one copy
  request_timeout       = "3600s"
  cpu_always_on         = false
  startup_cpu_boost     = true # shorter cold starts after scaling to zero
  cloudsql_connection   = module.demo_database[0].connection_name
  gcs_volumes = {
    data = {
      bucket        = module.demo_data_bucket[0].name
      mount_options = ["uid=${local.backend_uid}", "gid=${local.backend_uid}"]
    }
  }

  containers = [
    {
      name       = "frontend"
      image      = local.image.frontend
      port       = 8080
      cpu        = "1"
      memory     = "512Mi"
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
      cpu           = "1"
      memory        = "2Gi"
      env           = local.demo_backend_env
      volume_mounts = { cloudsql = "/cloudsql", data = "/data" }
      secret_env = {
        SECRET_KEY    = local.demo_sid["secret-key"]
        DATABASE_URL  = local.demo_sid["database-url"]
        DEMO_PASSWORD = local.demo_sid["demo-password"]
      }
      startup_probe = {
        port              = 8000
        http_path         = "/readyz"
        initial_delay     = 5
        period            = 5
        failure_threshold = 36 # up to ~3 min (first start seeds the demo data)
      }
      liveness_probe = {
        port      = 8000
        http_path = "/healthz"
      }
    },
  ]

  depends_on = [module.demo_secrets, module.demo_sa_run, module.demo_data_bucket]
}
