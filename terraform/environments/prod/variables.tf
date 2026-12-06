variable "project_id" {
  description = "GCP project id"
  type        = string
}

variable "region" {
  description = "Region for every regional resource"
  type        = string
  default     = "asia-south1"
}

variable "name_prefix" {
  description = "Prefix of resource names"
  type        = string
  default     = "agents"
}

variable "image_tag" {
  description = "Tag of the images in Artifact Registry. Empty = create only the base infrastructure (no jobs, no service). Set by the Makefile."
  type        = string
  default     = ""
}

# ------------------------------------------------------------------ database
variable "db_version" {
  type    = string
  default = "POSTGRES_18" # same major version as local development
}

# Sandbox profile (the console's "Sandbox" preset has no API equivalent; these are its settings): Enterprise edition,
# shared-core machine, single zone, daily backups without point-in-time recovery. Not covered by the Cloud SQL SLA.
# To move up later: db_tier = "db-custom-1-3840" (1 dedicated vCPU / 3.75 GB) and db_pitr = true; changing the tier
# restarts the instance (a few minutes of downtime), the data stays.
variable "db_tier" {
  description = "Cloud SQL machine type. db-f1-micro = shared vCPU / 0.6 GB / max 25 connections (cheapest; pools sized for it)."
  type        = string
  default     = "db-f1-micro"
}

variable "db_backups_enabled" {
  description = "Automated daily Cloud SQL backups. false = no backups and no point-in-time recovery (owner-accepted for the 15-day run)"
  type        = bool
  default     = true
}

variable "data_bucket_versions" {
  description = "Application files (/data bucket): keep previous versions 30 days and deleted objects 7 days. false = no copies kept (owner-accepted for the 15-day run)"
  type        = bool
  default     = true
}

variable "db_pitr" {
  description = "Point-in-time recovery (keeps transaction logs; needs db_backups_enabled). Off in sandbox: daily backups only."
  type        = bool
  default     = false
}

variable "db_deletion_protection" {
  description = "Blocks deleting the Cloud SQL instance (Terraform and API). Set false only to tear everything down."
  type        = bool
  default     = true
}

# ------------------------------------------------------------------ application
variable "app_env" {
  description = "APP_ENV of the backend: demo (allows demo users), pilot or production (live profiles: no demo data or demo password)"
  type        = string
  default     = "demo"
}

variable "seed_demo_data" {
  description = "Load demo users + fixture masters at start-up (refused by the app when app_env = production)"
  type        = bool
  default     = true
}

variable "db_backups_retained" {
  description = "Daily Cloud SQL backups kept (one per day: 30 = 30-day retention)"
  type        = number
  default     = 7
}

variable "budget_thresholds" {
  description = "Budget alert thresholds as fractions of budget_inr (alerts only, never a spending cap)"
  type        = list(number)
  default     = [0.5, 0.9, 1.0]
}

variable "allow_simulated_integrations" {
  description = "pilot/production only start when true: AG-03/05/08 are simulated agents and the PO ERP reference is a placeholder (ERP is not applicable). Owner acceptance required"
  type        = bool
  default     = false
}

variable "backend_env" {
  description = "Extra non-secret backend environment variables (e.g. LLM_DAILY_BUDGET_INR, WORKER_COUNT)"
  type        = map(string)
  default     = {}
}

# ------------------------------------------------------------------ LLM gateway (Microsoft Foundry upstream)
variable "foundry_resource" {
  description = "Foundry resource NAME (the <name> in https://<name>.services.ai.azure.com), not a URL"
  type        = string
}

variable "claude_fast_model" {
  description = "Foundry deployment name behind fast-model"
  type        = string
  default     = "claude-haiku-5-5"
}

variable "claude_standard_model" {
  description = "Foundry deployment name behind standard-model"
  type        = string
  default     = "claude-sonnet-5-5"
}

variable "claude_reasoning_model" {
  description = "Foundry deployment name behind reasoning-model"
  type        = string
  default     = "claude-opus-5-5"
}

variable "gateway_env" {
  description = "Extra non-secret gateway environment variables: rate limits and budgets from keys.yaml (LLM_PROVIDER_RPM_LIMIT, ...)"
  type        = map(string)
  default     = {}
}

# ------------------------------------------------------------------ cost
variable "startup_cpu_boost" {
  description = "Startup CPU boost for the service's containers (shorter cold starts; billed only during start-up)"
  type        = bool
  default     = false
}

variable "cpu_always_on" {
  description = "false = request-based billing (cheapest; background work pauses while nobody is connected). true = CPU always on."
  type        = bool
  default     = false
}

variable "budget_inr" {
  description = "Budget in INR (the billing account's currency): per calendar month, or for the whole budget_start_date..budget_end_date period. Alert e-mails at the thresholds (+ a forecast of 100% for a monthly budget). Alerts only: nothing is stopped."
  type        = number
  default     = 5000
}

# ------------------------------------------------------------------ Cloud Run sizing
variable "frontend_resources" {
  type    = object({ cpu = string, memory = string })
  default = { cpu = "1", memory = "256Mi" }
}

variable "backend_resources" {
  type    = object({ cpu = string, memory = string })
  default = { cpu = "1", memory = "1Gi" }
}

variable "gateway_resources" {
  type    = object({ cpu = string, memory = string })
  default = { cpu = "1", memory = "1536Mi" }
}

# ------------------------------------------------------------------ time-boxed run and operations check
variable "budget_start_date" {
  description = "YYYY-MM-DD. With budget_end_date: one budget for that fixed period (a time-boxed deployment) instead of a monthly one"
  type        = string
  default     = ""
}

variable "budget_end_date" {
  description = "YYYY-MM-DD, last day (inclusive) of the fixed budget period"
  type        = string
  default     = ""
}

variable "ops_check_schedule" {
  description = "Cron (Asia/Kolkata) for the ops-check job: python -m app.platform.ops check --no-gateway"
  type        = string
  default     = "30 8 * * *"
}

variable "alert_email" {
  description = "Optional: e-mail notified when an ops-check execution fails (warning or critical alerts, or the check could not run). Empty = no notification channel; read the job's execution history instead"
  type        = string
  default     = ""
}

# ------------------------------------------------------------------ public demo (demo.tf)
variable "demo_enabled" {
  description = "Run the isolated public demo (service <name_prefix>-demo, own Cloud SQL instance, bucket, identities and secrets; APP_ENV=demo, passwordless demo sign-in, mock model, mail simulator)"
  type        = bool
  default     = false
}

variable "demo_login_email" {
  description = "Seeded account the demo signs every visitor in to without a password (DEMO_LOGIN_EMAIL). It must exist in the demo database (SEED_DEMO_DATA seeds it)"
  type        = string
  default     = "admin@company.example"
}

variable "demo_db_tier" {
  description = "Cloud SQL tier of the demo instance (fixture data only; db-f1-micro allows 25 connections)"
  type        = string
  default     = "db-f1-micro"
}

variable "demo_min_instances" {
  description = "0 = the demo scales to zero when idle (cheapest; the first visit afterwards waits for start-up); 1 = always warm"
  type        = number
  default     = 0
}
