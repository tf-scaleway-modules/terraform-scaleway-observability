# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              MAIN RESOURCES                                  ║
# ║                                                                              ║
# ║  Cockpit data sources, tokens, their Secret Manager copies, alert manager.   ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# ==============================================================================
# Custom data sources
# ==============================================================================

resource "scaleway_cockpit_source" "this" {
  for_each = local.data_sources

  name           = each.value.name
  type           = each.value.type
  retention_days = each.value.retention_days
  project_id     = var.project_id
  region         = var.region

  lifecycle {
    # name is ForceNew and a replacement drops the stored data: an edit of the
    # module name or of an explicit name later must not destroy it. A deliberate
    # rename uses -replace.
    ignore_changes = [name]
  }
}

# ==============================================================================
# Tokens
# ==============================================================================

# DEVIATION(terraform-security): secret_key is Computed + Sensitive and the
# resource has no write-only argument (provider v2.93.0, cockpit/token.go), so
# the key lands in state (sensitive). It is copied to Secret Manager below.
resource "scaleway_cockpit_token" "this" {
  for_each = local.tokens

  name       = each.value.name
  project_id = var.project_id
  region     = var.region

  # All nine flags are sent (default false): the provider reads all nine back and
  # grants write_metrics + write_logs to a token without scopes.
  scopes {
    query_metrics       = each.value.scopes.query_metrics
    write_metrics       = each.value.scopes.write_metrics
    setup_metrics_rules = each.value.scopes.setup_metrics_rules
    query_logs          = each.value.scopes.query_logs
    write_logs          = each.value.scopes.write_logs
    setup_logs_rules    = each.value.scopes.setup_logs_rules
    setup_alerts        = each.value.scopes.setup_alerts
    query_traces        = each.value.scopes.query_traces
    write_traces        = each.value.scopes.write_traces
  }
}

# ==============================================================================
# Secret Manager copy of the token keys
# ==============================================================================

resource "scaleway_secret" "token" {
  for_each = local.secrets

  name        = each.value.name
  description = "Cockpit token ${each.value.name}"
  path        = var.secret_manager.path
  tags        = var.tags
  project_id  = var.project_id
  region      = var.region
}

resource "scaleway_secret_version" "token" {
  for_each = local.secrets

  secret_id = scaleway_secret.token[each.key].id
  region    = var.region

  # Write-only: the copy adds no second entry to state. A replaced token has a new
  # id, hence a new version number, hence a new secret version with the new key.
  data_wo         = scaleway_cockpit_token.this[each.key].secret_key
  data_wo_version = parseint(substr(sha256(scaleway_cockpit_token.this[each.key].id), 0, 7), 16)
}

# ==============================================================================
# Alert manager
# ==============================================================================

resource "scaleway_cockpit_alert_manager" "this" {
  for_each = local.alert_manager

  project_id              = var.project_id
  region                  = var.region
  preconfigured_alert_ids = each.value.preconfigured_alert_ids

  # Sorted so the order read back from the API never differs.
  dynamic "contact_points" {
    for_each = sort(each.value.contact_emails)

    content {
      email = contact_points.value
    }
  }
}
