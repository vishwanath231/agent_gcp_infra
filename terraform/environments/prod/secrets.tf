# All secrets live in Secret Manager. Generated values are also in the Terraform state (private, versioned bucket).
# The Foundry key and the Outlook client secret are created empty and filled by `make foundry-key` / `make outlook-secret`,
# so they never enter the state.

locals {
  generated_passwords = toset([
    "secret-key",
    "db-admin-password",
    "db-migrator-password",
    "db-app-password",
    "db-readonly-password",
    "litellm-db-password",
    "demo-password",
    "metrics-token",
    "tick-token", # Cloud Scheduler -> POST /api/v1/internal/tick (request-based CPU only; see app.tf)
  ])
  gateway_keys = toset(["litellm-master-key", "litellm-sales-key", "litellm-procurement-key"])
  derived      = toset(["database-url", "migration-database-url", "litellm-database-url"])

  pw   = { for k, v in random_password.pw : k => v.result }
  sock = module.database.socket_dir

  secret_values = merge(
    local.pw,
    { for k, v in random_password.gw_key : k => "sk-${v.result}" },
    {
      # backend: runtime role (DML only) and schema owner (Alembic)
      "database-url"           = "postgresql+psycopg://agents_app:${local.pw["db-app-password"]}@/${local.app_db}?host=${local.sock}"
      "migration-database-url" = "postgresql+psycopg://agents_migrator:${local.pw["db-migrator-password"]}@/${local.app_db}?host=${local.sock}"
      # gateway (Prisma): schema litellm only; small pool for the 25-connection sandbox database
      "litellm-database-url" = "postgresql://litellm_gateway:${local.pw["litellm-db-password"]}@localhost/${local.app_db}?host=${local.sock}&schema=litellm&connection_limit=3"
    },
  )
}

# Letters and digits only: safe in URLs and accepted by provision_keys.py's key format.
resource "random_password" "pw" {
  for_each = local.generated_passwords
  length   = 40
  special  = false
}

resource "random_password" "gw_key" {
  for_each = local.gateway_keys
  length   = 40
  special  = false
}

module "secrets" {
  source       = "../../modules/secrets"
  project_id   = var.project_id
  prefix       = var.name_prefix
  location     = var.region
  value_names  = setunion(local.generated_passwords, local.gateway_keys, local.derived)
  values       = local.secret_values
  manual_names = ["foundry-api-key", "outlook-client-secret"] # filled by `make foundry-key` / `make outlook-secret`

  identities = {
    run  = module.sa_run.member
    jobs = module.sa_jobs.member
  }

  # Least privilege: each identity reads only what it uses.
  accessors = {
    "secret-key"              = ["run", "jobs"]
    "database-url"            = ["run", "jobs"]
    "demo-password"           = ["run"]
    "metrics-token"           = ["run"]
    "tick-token"              = ["run"]
    "litellm-sales-key"       = ["run", "jobs"]
    "litellm-procurement-key" = ["run", "jobs"]
    "litellm-master-key"      = ["run"]
    "litellm-db-password"     = ["run", "jobs"]
    "litellm-database-url"    = ["run"]
    "foundry-api-key"         = ["run"]
    "outlook-client-secret"   = ["run", "jobs"] # backend and ops-check (run), migrate (jobs): all load the same profile
    "db-admin-password"       = ["jobs"]
    "db-migrator-password"    = ["jobs"]
    "db-app-password"         = ["jobs"]
    "db-readonly-password"    = ["jobs"]
    "migration-database-url"  = ["jobs"]
  }

  depends_on = [module.services]
}
