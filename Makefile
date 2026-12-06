# GCP deployment of agent-frontend + agent-backend + litellm-gateway. Run from this folder (gcp-infra).
# Needs: gcloud, terraform, docker (Docker Desktop running) and Git for Windows' sh on PATH.
#
# First time:   make login bootstrap init infra foundry-key first-release
# Every update: make release
# Environment:  production only -> terraform/environments/prod; state prefix <name_prefix>/prod
.ONESHELL:
SHELL := sh
.SHELLFLAGS := -eu -c

TF_DIR      := terraform/environments/prod
TFVARS_FILE := $(TF_DIR)/terraform.tfvars
tfvar = $(shell sed -n 's/^$(1)[[:space:]]*=[[:space:]]*"\(.*\)".*/\1/p' $(TFVARS_FILE) 2>/dev/null)

PROJECT  := $(call tfvar,project_id)
REGION   := $(or $(call tfvar,region),asia-south1)
PREFIX   := $(or $(call tfvar,name_prefix),agents)
STATE_BUCKET := $(PROJECT)-tfstate
REGISTRY := $(REGION)-docker.pkg.dev/$(PROJECT)/$(PREFIX)
TAG_FILE := .image-tag
TAG      := $(shell cat $(TAG_FILE) 2>/dev/null)

# Public demo (demo.tf): on when terraform.tfvars has demo_enabled = true
DEMO     := $(shell grep -Eq '^demo_enabled[[:space:]]*=[[:space:]]*true' $(TFVARS_FILE) 2>/dev/null && echo 1)
DEMO_JOBS := -target='module.demo_job_dbinit[0]' -target='module.demo_job_migrate[0]'

TF       := terraform -chdir=$(TF_DIR)
APPROVE  := $(if $(AUTO),-auto-approve,)
TF_ARGS  := -var image_tag=$(TAG) $(APPROVE)

APP_REPOS := ..
PLATFORM  := --platform linux/amd64

.PHONY: help login bootstrap init plan infra foundry-key check-foundry-key outlook-secret build push jobs dbinit migrate deploy \
        release first-release url logs demo-password ops-check ops-check-result check-tag destroy destroy-state leftovers fmt validate \
        check-demo demo-up demo-jobs demo-dbinit demo-migrate demo-deploy demo-url demo-logs

help:
	@echo "First time:   make login bootstrap init infra foundry-key first-release"
	@echo "Every update: make release            (build, push, migrate, deploy)"
	@echo "Other:        make plan | url | logs | ops-check | ops-check-result | demo-password | migrate | fmt | validate"
	@echo "Public demo:  set demo_enabled = true, then make demo-up   (also: demo-url | demo-logs; make release keeps it current)"
	@echo "End of run:   make destroy destroy-state leftovers   (deletes everything, including the database)"
	@echo "Add AUTO=1 to skip Terraform's yes/no prompts.   project=$(PROJECT) region=$(REGION) tag=$(TAG)"

# ---------------------------------------------------------------- one-time setup
login:
	gcloud auth login
	gcloud auth application-default login
	gcloud config set project $(PROJECT)
	gcloud auth application-default set-quota-project $(PROJECT)

# Terraform state bucket (private, versioned) + the APIs Terraform itself needs
bootstrap:
	test -n "$(PROJECT)" || { echo "set project_id in $(TFVARS_FILE)"; exit 1; }
	gcloud services enable serviceusage.googleapis.com cloudresourcemanager.googleapis.com storage.googleapis.com --project $(PROJECT)
	if ! gcloud storage buckets describe gs://$(STATE_BUCKET) --project $(PROJECT) >/dev/null 2>&1; then
	  gcloud storage buckets create gs://$(STATE_BUCKET) --project $(PROJECT) --location $(REGION) \
	    --uniform-bucket-level-access --public-access-prevention
	fi
	gcloud storage buckets update gs://$(STATE_BUCKET) --versioning --clear-soft-delete

init:
	$(TF) init -backend-config="bucket=$(STATE_BUCKET)" -backend-config="prefix=$(PREFIX)/prod"

# ---------------------------------------------------------------- infrastructure
plan:
	$(TF) plan -var image_tag=$(TAG)

fmt:
	terraform fmt -recursive terraform

validate:
	terraform fmt -recursive -check terraform
	$(TF) validate

# APIs, registry, bucket, service accounts, secrets, Cloud SQL (the first apply takes ~10-15 min for Cloud SQL)
infra:
	$(TF) apply $(TF_ARGS)

# Adds the Foundry API key to Secret Manager (it never goes into Terraform state). Re-run to rotate it.
foundry-key:
	printf 'Paste the Foundry API key and press Enter: '
	stty -echo 2>/dev/null || true
	read -r key
	stty echo 2>/dev/null || true
	echo
	test -n "$$key" || { echo "empty key, nothing stored"; exit 1; }
	printf '%s' "$$key" | gcloud secrets versions add $(PREFIX)-foundry-api-key --data-file=- --project $(PROJECT)

# Adds the Outlook (Entra app) client secret to Secret Manager (never in Terraform state or terraform.tfvars).
# Needed before a deploy with OUTLOOK_ENABLED="true" in backend_env. Re-run to rotate it.
outlook-secret:
	printf 'Paste the Outlook client secret and press Enter: '
	stty -echo 2>/dev/null || true
	read -r key
	stty echo 2>/dev/null || true
	echo
	test -n "$$key" || { echo "empty secret, nothing stored"; exit 1; }
	printf '%s' "$$key" | gcloud secrets versions add $(PREFIX)-outlook-client-secret --data-file=- --project $(PROJECT)

check-foundry-key:
	if grep -q 'CHANGE-ME' $(TFVARS_FILE); then echo "set foundry_resource in $(TFVARS_FILE)"; exit 1; fi
	gcloud secrets versions list $(PREFIX)-foundry-api-key --filter=state=enabled --format='value(name)' --project $(PROJECT) | grep -q . \
	  || { echo "No Foundry key in Secret Manager: run make foundry-key"; exit 1; }

# ---------------------------------------------------------------- images (built locally, no Cloud Build)
build:
	tag=$$(date +%Y%m%d-%H%M%S)
	docker build $(PLATFORM) -t $(REGISTRY)/agent-backend:$$tag $(APP_REPOS)/agent-backend
	docker build $(PLATFORM) -t $(REGISTRY)/agent-frontend:$$tag $(APP_REPOS)/agent-frontend
	docker build $(PLATFORM) -f docker/litellm.Dockerfile --build-context infra=docker \
	  -t $(REGISTRY)/litellm-gateway:$$tag $(APP_REPOS)/litellm-gateway
	docker build $(PLATFORM) -f docker/dbinit.Dockerfile \
	  --build-context initdb=$(APP_REPOS)/agent-backend/deploy/postgres/initdb \
	  --build-context gwscripts=$(APP_REPOS)/litellm-gateway/scripts \
	  -t $(REGISTRY)/dbinit:$$tag docker
	echo "$$tag" > $(TAG_FILE)
	echo "built tag $$tag"

check-tag:
	test -n "$(TAG)" || { echo "no image tag yet: run make build"; exit 1; }

push: check-tag
	gcloud auth configure-docker $(REGION)-docker.pkg.dev --quiet
	for img in agent-backend agent-frontend litellm-gateway dbinit; do docker push $(REGISTRY)/$$img:$(TAG); done

# ---------------------------------------------------------------- deploy
# Jobs first (with the new image), so the database is migrated before the new service revision starts.
jobs: check-tag
	$(TF) apply $(TF_ARGS) -target='module.job_dbinit[0]' -target='module.job_migrate[0]' $(if $(DEMO),$(DEMO_JOBS),)

dbinit:
	gcloud run jobs execute $(PREFIX)-dbinit --region $(REGION) --project $(PROJECT) --wait

migrate:
	gcloud run jobs execute $(PREFIX)-migrate --region $(REGION) --project $(PROJECT) --wait

deploy: check-tag check-foundry-key
	$(TF) apply $(TF_ARGS)
	$(MAKE) --no-print-directory url

# Each step is a separate make run so the tag written by `build` is picked up. With the demo on, its database is
# initialised (idempotent) and migrated too, before `deploy` rolls both services to the new images.
release:
	$(MAKE) build
	$(MAKE) push jobs migrate $(if $(DEMO),demo-dbinit demo-migrate,) deploy

first-release:
	$(MAKE) check-foundry-key
	$(MAKE) build
	$(MAKE) push jobs dbinit migrate deploy

# ---------------------------------------------------------------- operate
url:
	@gcloud run services describe $(PREFIX) --region $(REGION) --project $(PROJECT) --format='value(status.url)'

logs:
	gcloud logging read 'resource.type="cloud_run_revision" AND resource.labels.service_name="$(PREFIX)"' \
	  --project $(PROJECT) --limit 100 --freshness 1h --format='value(timestamp,labels.container_name,textPayload,jsonPayload.message)'

# Runs the daily operations check now (also scheduled by Cloud Scheduler) and prints its result.
# Exit 1 = WARNING, 2 = CRITICAL (Cloud Run shows both as a failed execution). The output is read by execution name:
# gcloud ignores --freshness with --order asc, and Logging needs a few seconds to receive the job's lines.
ops-check:
	gcloud run jobs execute $(PREFIX)-ops-check --region $(REGION) --project $(PROJECT) --wait || true
	exe=$$(gcloud run jobs executions list --job $(PREFIX)-ops-check --region $(REGION) --project $(PROJECT) \
	  --sort-by=~metadata.creationTimestamp --limit 1 --format='value(metadata.name)')
	echo "execution $$exe:"
	out=
	for i in 1 2 3 4 5 6; do
	  out=$$(gcloud logging read "resource.type=\"cloud_run_job\" AND labels.\"run.googleapis.com/execution_name\"=\"$$exe\" AND textPayload:*" \
	    --project $(PROJECT) --order asc --format='value(textPayload)')
	  if [ -n "$$out" ]; then break; fi
	  sleep 10
	done
	echo "$${out:-no output in Logging yet: run make ops-check-result in a minute}"

# Prints the output of the latest operations check (scheduled or manual) without starting a new one
ops-check-result:
	exe=$$(gcloud run jobs executions list --job $(PREFIX)-ops-check --region $(REGION) --project $(PROJECT) \
	  --sort-by=~metadata.creationTimestamp --limit 1 --format='value(metadata.name)')
	echo "execution $$exe:"
	gcloud logging read "resource.type=\"cloud_run_job\" AND labels.\"run.googleapis.com/execution_name\"=\"$$exe\" AND textPayload:*" \
	  --project $(PROJECT) --order asc --format='value(textPayload)'

demo-password:
	@gcloud secrets versions access latest --secret $(PREFIX)-demo-password --project $(PROJECT); echo

# ---------------------------------------------------------------- public demo (demo.tf; isolated, fixture data only)
# First start: make demo-up (~15 min: its own Cloud SQL instance). Afterwards `make release` keeps it on the new images.
check-demo:
	test -n "$(DEMO)" || { echo "the demo is off: set demo_enabled = true in $(TFVARS_FILE)"; exit 1; }

demo-up: check-demo check-tag
	$(MAKE) --no-print-directory demo-jobs demo-dbinit demo-migrate demo-deploy

# Instance, bucket, identities, secrets and the two jobs (the targets pull in only what they depend on)
demo-jobs: check-demo check-tag
	$(TF) apply $(TF_ARGS) $(DEMO_JOBS)

demo-dbinit: check-demo
	gcloud run jobs execute $(PREFIX)-demo-dbinit --region $(REGION) --project $(PROJECT) --wait

demo-migrate: check-demo
	gcloud run jobs execute $(PREFIX)-demo-migrate --region $(REGION) --project $(PROJECT) --wait

demo-deploy: check-demo check-tag
	$(TF) apply $(TF_ARGS) -target='module.demo_app[0]'
	$(MAKE) --no-print-directory demo-url

demo-url:
	@gcloud run services describe $(PREFIX)-demo --region $(REGION) --project $(PROJECT) --format='value(status.url)'

demo-logs:
	gcloud logging read 'resource.type="cloud_run_revision" AND resource.labels.service_name="$(PREFIX)-demo"' \
	  --project $(PROJECT) --limit 100 --freshness 1h --format='value(timestamp,labels.container_name,textPayload,jsonPayload.message)'

# ---------------------------------------------------------------- end of the run (irreversible)
# Deletes the service, jobs, scheduler, database, data bucket, images, secrets, budget and alert. No backup exists and
# none is taken. Keeps only the Terraform state bucket: `make destroy-state` afterwards, then `make leftovers`.
destroy:
	printf 'Business records needed for retention exported, and deletion authorised in writing? (yes/no): '
	read -r ok
	test "$$ok" = "yes" || { echo "aborted: confirm retention and deletion authorisation first"; exit 1; }
	printf 'This deletes EVERYTHING, including the database (there are no backups). Type the project id to confirm: '
	read -r ans
	test "$$ans" = "$(PROJECT)" || { echo "aborted"; exit 1; }
	$(TF) apply -auto-approve -var image_tag=$(TAG) -var db_deletion_protection=false \
	  -target=module.database -target=module.data_bucket
	$(TF) destroy -auto-approve -var image_tag=$(TAG) -var db_deletion_protection=false
	rm -f $(TAG_FILE)

# After `make destroy`: the Terraform state bucket (all versions)
destroy-state:
	printf 'Delete the Terraform state bucket gs://$(STATE_BUCKET)? Type the project id to confirm: '
	read -r ans
	test "$$ans" = "$(PROJECT)" || { echo "aborted"; exit 1; }
	gcloud storage rm -r --all-versions gs://$(STATE_BUCKET) --project $(PROJECT)

# Read-only: anything billable left in the project (every list should be empty)
leftovers:
	for c in "run services list --region $(REGION)" "run jobs list --region $(REGION)" \
	  "scheduler jobs list --location $(REGION)" "sql instances list" "sql backups list --instance=-" \
	  "storage buckets list" "artifacts repositories list --location $(REGION)" "secrets list"; do \
	  echo "== gcloud $$c"; gcloud $$c --project $(PROJECT) || true; done
