# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              MODULE OUTPUTS                                  ║
# ║                                                                              ║
# ║  Data sources, tokens (secret references) and alert manager URL. The token   ║
# ║  keys are never exposed unless secret_manager.enabled is false.              ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

output "project_id" {
  description = "The ID of the Scaleway project of the Cockpit resources (the `project_id` input when set, else the provider default project read from a created resource; null when nothing is created)."
  value = try(coalesce(
    var.project_id,
    try(values(scaleway_cockpit_source.this)[0].project_id, null),
    try(values(scaleway_cockpit_token.this)[0].project_id, null),
    try(values(scaleway_cockpit_alert_manager.this)[0].project_id, null),
  ), null)
}

output "region" {
  description = "The region of the Cockpit resources (the `region` input when set, else the provider default region read from a created resource; null when nothing is created)."
  value = try(coalesce(
    var.region,
    try(values(scaleway_cockpit_source.this)[0].region, null),
    try(values(scaleway_cockpit_token.this)[0].region, null),
    try(values(scaleway_cockpit_alert_manager.this)[0].region, null),
  ), null)
}

output "data_sources" {
  description = "Custom data sources by key: `id`, `name`, `type`, `retention_days`, `url` and `push_url` (endpoints, not secrets)."
  value = {
    for k, s in scaleway_cockpit_source.this : k => {
      id             = s.id
      name           = s.name
      type           = s.type
      retention_days = s.retention_days
      url            = s.url
      push_url       = s.push_url
    }
  }
}

output "tokens" {
  description = "Tokens by key: `id`, `name` and the Secret Manager reference of the key (`secret_id`, `secret_name`; null when `secret_manager.enabled` is false). Never the key itself."
  value = {
    for k, t in scaleway_cockpit_token.this : k => {
      id          = t.id
      name        = t.name
      secret_id   = try(scaleway_secret.token[k].id, null)
      secret_name = try(scaleway_secret.token[k].name, null)
    }
  }
}

output "token_secret_keys" {
  description = "Token secret keys by key, sensitive. Empty unless `secret_manager.enabled` is false (explicit opt-out: the keys are then your responsibility)."
  # DEVIATION(terraform-security): sensitive output of a secret, only on the explicit opt-out.
  sensitive = true
  value     = var.secret_manager.enabled ? {} : { for k, t in scaleway_cockpit_token.this : k => t.secret_key }
}

output "alert_manager_url" {
  description = "URL of the alert manager, null when `alert_manager` is null."
  value       = try(scaleway_cockpit_alert_manager.this["this"].alert_manager_url, null)
}
