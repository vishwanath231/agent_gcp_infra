output "url" {
  description = "Public URL of the console"
  value       = local.deploy ? module.app[0].uri : "(not deployed yet: run make first-release)"
}

output "registry" {
  value = module.registry.repository_url
}

output "sql_connection_name" {
  value = module.database.connection_name
}

output "data_bucket" {
  value = module.data_bucket.name
}

output "foundry_secret" {
  description = "Secret that needs the Foundry API key (make foundry-key)"
  value       = module.secrets.secret_ids["foundry-api-key"]
}
