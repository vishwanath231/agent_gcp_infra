# No secrets here: they are generated into Secret Manager (the Foundry key is added with `make foundry-key`).

project_id = "project-13dd82f3-3571-4351-957"
region     = "asia-south1"

# Microsoft Foundry: resource NAME (https://<name>.services.ai.azure.com) and your DEPLOYMENT names
foundry_resource       = "CHANGE-ME"
claude_fast_model      = "claude-haiku-5-5"
claude_standard_model  = "claude-sonnet-5-5"
claude_reasoning_model = "claude-opus-5-5"

# Application mode. Keep "demo" for now: with "production" the backend refuses to seed users and has no other way
# to create the first login (and the fixture ERP data stays empty). Switch once a user-creation path exists.
app_env        = "demo"
seed_demo_data = true
