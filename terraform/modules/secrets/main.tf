# Secret Manager secrets with per-secret access.
#  - var.values:        secrets whose value Terraform knows (generated or derived); a version is created
#  - var.manual_names:  secrets created empty; the value is added outside Terraform (it never enters the state)
#  - var.accessors:     secret name => identity keys allowed to read it (roles/secretmanager.secretAccessor);
#                       var.identities maps each key to its IAM member. Keys are static so the plan works before the
#                       service accounts exist.
locals {
  names = setunion(var.value_names, var.manual_names)

  access = {
    for pair in flatten([
      for secret, ids in var.accessors : [for id in ids : { secret = secret, identity = id }]
    ]) : "${pair.secret}|${pair.identity}" => pair
  }
}

resource "google_secret_manager_secret" "this" {
  for_each = local.names

  project   = var.project_id
  secret_id = "${var.prefix}-${each.value}"

  replication {
    user_managed {
      replicas {
        location = var.location
      }
    }
  }
}

resource "google_secret_manager_secret_version" "this" {
  for_each = var.value_names

  secret      = google_secret_manager_secret.this[each.value].id
  secret_data = var.values[each.value]
}

resource "google_secret_manager_secret_iam_member" "access" {
  for_each = local.access

  project   = var.project_id
  secret_id = google_secret_manager_secret.this[each.value.secret].secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = var.identities[each.value.identity]
}
