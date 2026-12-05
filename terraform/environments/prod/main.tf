# Production environment: foundation (APIs, registry, identities, database, storage, budget).
# Secrets: secrets.tf.  Application (jobs + service): app.tf.

locals {
  app_db       = "manufacturing_agents"
  db_admin     = "agents_admin"
  backend_uid  = 10001 # user of the agent-backend image
  registry_url = module.registry.repository_url
}

module "services" {
  source     = "../../modules/project-services"
  project_id = var.project_id
  services = [
    "run.googleapis.com",
    "sqladmin.googleapis.com",
    "secretmanager.googleapis.com",
    "artifactregistry.googleapis.com",
    "storage.googleapis.com",
    "iam.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "billingbudgets.googleapis.com",
    "cloudbilling.googleapis.com",   # lets the budget module read the project's billing account (empty without it)
    "cloudscheduler.googleapis.com", # the daily ops-check trigger only
  ]
}

module "registry" {
  source        = "../../modules/artifact-registry"
  project_id    = var.project_id
  location      = var.region
  repository_id = var.name_prefix
  description   = "agent-backend, agent-frontend, litellm-gateway, dbinit"
  keep_recent   = 3

  depends_on = [module.services]
}

# ------------------------------------------------------------------ identities
module "sa_run" {
  source        = "../../modules/service-account"
  project_id    = var.project_id
  account_id    = "${var.name_prefix}-run"
  display_name  = "Cloud Run service (frontend + backend + gateway) and the ops-check job"
  project_roles = ["roles/cloudsql.client"]

  depends_on = [module.services]
}

module "sa_jobs" {
  source        = "../../modules/service-account"
  project_id    = var.project_id
  account_id    = "${var.name_prefix}-jobs"
  display_name  = "Cloud Run jobs (dbinit, migrate)"
  project_roles = ["roles/cloudsql.client"]

  depends_on = [module.services]
}

# Calls the Cloud Run Admin API to start the ops-check job; may run only that job (granted in app.tf)
module "sa_scheduler" {
  source       = "../../modules/service-account"
  project_id   = var.project_id
  account_id   = "${var.name_prefix}-sched"
  display_name = "Cloud Scheduler (starts the ops-check job)"

  depends_on = [module.services]
}

# ------------------------------------------------------------------ data
module "database" {
  source              = "../../modules/cloud-sql-postgres"
  project_id          = var.project_id
  region              = var.region
  name                = "${var.name_prefix}-pg"
  database_version    = var.db_version
  tier                = var.db_tier
  backups_enabled     = var.db_backups_enabled
  pitr_enabled        = var.db_pitr
  backups_retained    = var.db_backups_retained
  deletion_protection = var.db_deletion_protection
  admin_user          = local.db_admin
  admin_password      = random_password.pw["db-admin-password"].result

  depends_on = [module.services]
}

# /data of the backend: attachments, artifacts, generated files
module "data_bucket" {
  source     = "../../modules/gcs-bucket"
  project_id = var.project_id
  name       = "${var.project_id}-${var.name_prefix}-data"
  location   = var.region
  versioning = var.data_bucket_versions
  # no copies at all when versions are off: an overwritten or deleted file is gone immediately (also at teardown)
  soft_delete_days = var.data_bucket_versions ? null : 0
  force_destroy    = !var.db_deletion_protection # `make destroy` lifts protection on data and database together
  object_users     = { run = module.sa_run.member }

  depends_on = [module.services]
}

# ------------------------------------------------------------------ cost guard
module "budget" {
  source        = "../../modules/billing-budget"
  project_id    = var.project_id
  display_name  = "${var.name_prefix} (${var.project_id})"
  amount        = var.budget_inr
  currency_code = "INR"
  thresholds    = var.budget_thresholds
  start_date    = var.budget_start_date
  end_date      = var.budget_end_date

  depends_on = [module.services]
}
