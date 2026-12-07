# PRODUCTION values for the 15-day run (owner decision 06-Dec-2026: 15 days of operation, no backups, minimum cost, then
# full decommissioning; supersedes the 05-Dec values). No secrets here: they are generated into Secret Manager; the
# Foundry key is entered with `make foundry-key` and never enters the Terraform state. Use a DEDICATED project.
# Production checkout (worktree gcp-infra-prod, branch deploy/production-15day). Values applied 06-Dec-2026.

project_id = "project-13dd82f3-3571-4351-957"
region     = "asia-south1" # Mumbai (Cloud Run Tier 1 pricing)

# Microsoft Foundry through LiteLLM (resource NAME and DEPLOYMENT names). Only Haiku 5.5 and Sonnet 5.5 are used.
foundry_resource       = "rg-claudeagentapi-resource" # shared resource (owner confirmation 06-Dec-2026); key via `make foundry-key`
claude_fast_model      = "claude-haiku-5-5"
claude_standard_model  = "claude-sonnet-5-5"
claude_reasoning_model = "claude-sonnet-5-5"

# Live profile: no demo users, no demo password, no fixture data (the app refuses synthetic master data at start-up).
app_env        = "production"
seed_demo_data = false
# Production starts only when true: AG-03/05/08 are simulated agents computing from the maintained master data
# (ERP is not applicable). Set true only with the owner's written acceptance (part of the deployment approval).
allow_simulated_integrations = true # owner acceptance 06-Dec-2026 (AG-03/05/08 standalone)

# Cloud SQL Enterprise db-g1-small (shared vCPU, 1.7 GB, 50 connections; no Cloud SQL SLA), zonal, 10 GB SSD. NO
# backups and NO point-in-time recovery (owner accepts the risk), no final backup at deletion. Deletion protection on.
db_tier                = "db-g1-small"
db_backups_enabled     = false
db_pitr                = false
db_deletion_protection = true
# Application files: no previous versions, no soft-delete copies (deleted means deleted, also at teardown).
data_bucket_versions = false

# One instance (min = max = 1): 3 vCPU / 4.5 GiB, startup CPU boost, concurrency 80 (module default), timeout 3600 s;
# the gateway holds ~1.1 GiB at idle (owner configuration 06-Dec-2026).
# CPU billing, owner request 07-Dec-2026 (cost): request-based. Outlook is polled only while someone has the console
# open; every other scheduled job and queued task keeps running through the per-minute tick (app.tf header comment).
# true = back to CPU always allocated (Outlook polled around the clock, ~2x the Cloud Run cost).
cpu_always_on      = false
startup_cpu_boost  = true
frontend_resources = { cpu = "1", memory = "512Mi" }
backend_resources  = { cpu = "1", memory = "2Gi" }
gateway_resources  = { cpu = "1", memory = "2Gi" }

# Google Cloud budget alert: INR 10,000 for the whole 15-day run (fixed period, owner decision 06-Dec-2026), alerts at
# 50 %, 80 %, 100 % of actual spend. Alerts only, never a cap. Model spend (Azure) is separate.
budget_inr        = 10000
budget_thresholds = [0.5, 0.8, 1.0]
budget_start_date = "2026-12-06" # go-live day
budget_end_date   = "2026-12-21" # go-live + 15 days (teardown day)

# Daily operations check (Cloud Run job, 08:30 IST). Optional e-mail when it reports alerts; empty = job history only.
ops_check_schedule = "30 8 * * *"
alert_email        = "vishwanatharuchunan@gmail.com"

# Model spend, activated 06-Dec-2026 (owner decision): the app refuses model calls once today's spend reaches
# LLM_DAILY_BUDGET_INR = 166 (Azure budget INR 5,000/month / 30); the gateway caps below are hard USD/day limits.
gateway_env = {
  LLM_GATEWAY_DAILY_BUDGET_USD     = "2"
  LLM_SALES_DAILY_BUDGET_USD       = "1"
  LLM_PROCUREMENT_DAILY_BUDGET_USD = "1"
  LLM_AGENT_KEY_TTL                = "90d"
}
backend_env = {
  LLM_DAILY_BUDGET_INR = "166"
  WORKER_COUNT         = "2"   # two concurrent background tasks; the API runs one uvicorn worker (image default)
  OUTLOOK_POLL_SECONDS = "120" # used only once Outlook is authorised and enabled
  # app.tf defaults are MAIL_MODE=simulator and ALLOW_EXTERNAL_SEND=false; the entries below override them.

  # --- Outlook mailbox (owner authorisation 06-Dec-2026). Values from agent-backend/.env (personal Microsoft account);
  # both production redirect URIs are registered in Entra. The client secret is in Secret Manager
  # (agents-outlook-client-secret, `make outlook-secret`), never here. nginx forwards /auth/outlook/callback.
  # After the deploy, an administrator connects the mailbox in Admin & policies > Mail.
  OUTLOOK_ENABLED      = "true"
  MAIL_MODE            = "outlook"
  OUTLOOK_CLIENT_ID    = "b7868e34-e329-4c85-8cf4-5f27a10844b7"
  OUTLOOK_TENANT_ID    = "consumers"
  OUTLOOK_EMAIL        = "vishwanatharuchunan@gmail.com"
  OUTLOOK_REDIRECT_URI = "https://agents-hcnt2ze6ia-el.a.run.app/auth/outlook/callback" # registered in Entra
  FRONTEND_URL         = "https://agents-hcnt2ze6ia-el.a.run.app"                       # where the callback returns the browser

  # --- External sending (owner authorisation 06-Dec-2026). Sends only approved messages, only to the allowlist below.
  ALLOW_EXTERNAL_SEND         = "true"
  EXTERNAL_SEND_AUTHORIZATION = "Owner written authorisation 06-Dec-2026 (activation chat): external sending via Outlook, allowlisted recipients only"
  MAIL_ALLOWED_RECIPIENTS     = "vishwanatharuchunan@outlook.com,vishwanathvishwabai@gmail.com,vishwanathvishwabai+su2009@gmail.com,vishwanathvishwabai+su2010@gmail.com,vishwanathvishwabai+su2011@gmail.com" # outlook from the local .env; gmail added 06-Dec-2026 by owner authorisation (E2E business test: Gmail plays the customer); +su2009/+su2010/+su2011 plus addresses added 06-Dec-2026 by owner authorisation (Gmail plays suppliers SU-2009/2010/2011). Widen to real customer/supplier domains only when authorised
}

# Public demo (owner decision 06-Dec-2026, demo.tf): a separate service with its own database, bucket, identities and
# secrets; APP_ENV=demo, every visitor signed in as demo_login_email without a password, fixture data, mock model,
# mail simulator. Production above stays password-only. First start: make demo-up.
demo_enabled     = false # removed 06-Dec-2026 (owner): production only
demo_login_email = "admin@company.example"
