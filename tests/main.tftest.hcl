mock_provider "scaleway" {
  mock_resource "scaleway_cockpit_source" {
    defaults = {
      id       = "fr-par/11111111-2222-3333-4444-555555555555"
      url      = "https://11111111-2222-3333-4444-555555555555.logs.cockpit.fr-par.scw.cloud"
      push_url = "https://11111111-2222-3333-4444-555555555555.logs.cockpit.fr-par.scw.cloud/loki/api/v1/push"
    }
  }

  mock_resource "scaleway_cockpit_token" {
    defaults = {
      id         = "fr-par/66666666-2222-3333-4444-555555555555"
      secret_key = "mock-secret-key"
    }
  }

  mock_resource "scaleway_secret" {
    defaults = {
      id = "fr-par/77777777-2222-3333-4444-555555555555"
    }
  }

  mock_resource "scaleway_cockpit_alert_manager" {
    defaults = {
      alert_manager_url = "https://alerts.example.invalid"
    }
  }
}

variables {
  name = "test-obs"
}

# ------------------------------------------------------------------------------
# Happy paths
# ------------------------------------------------------------------------------

run "nothing_by_default" {
  command = plan

  assert {
    condition = (
      length(scaleway_cockpit_source.this) == 0 &&
      length(scaleway_cockpit_token.this) == 0 &&
      length(scaleway_secret.token) == 0 &&
      length(scaleway_cockpit_alert_manager.this) == 0
    )
    error_message = "Only the name set must plan no resource"
  }
}

run "data_sources" {
  command = plan

  variables {
    region = "nl-ams"
    data_sources = {
      m = { type = "metrics", retention_days = 31 }
      l = { type = "logs", retention_days = 7, name = "custom-logs" }
      t = { type = "traces", retention_days = 1 }
    }
  }

  assert {
    condition = (
      scaleway_cockpit_source.this["m"].name == "test-obs-m" &&
      scaleway_cockpit_source.this["m"].type == "metrics" &&
      scaleway_cockpit_source.this["m"].retention_days == 31 &&
      scaleway_cockpit_source.this["l"].name == "custom-logs" &&
      scaleway_cockpit_source.this["t"].type == "traces" &&
      scaleway_cockpit_source.this["t"].region == "nl-ams"
    )
    error_message = "Sources must get the prefixed or explicit name, type, retention and region"
  }
}

run "push_only_token_sends_nine_flags" {
  command = plan

  variables {
    project_id = "11111111-2222-3333-4444-555555555555"
    tags       = ["purpose=test"]
    tokens = {
      agent = { scopes = { write_metrics = true, write_logs = true } }
    }
  }

  assert {
    condition = (
      scaleway_cockpit_token.this["agent"].name == "test-obs-agent" &&
      scaleway_cockpit_token.this["agent"].project_id == "11111111-2222-3333-4444-555555555555" &&
      one(scaleway_cockpit_token.this["agent"].scopes).write_metrics &&
      one(scaleway_cockpit_token.this["agent"].scopes).write_logs &&
      !one(scaleway_cockpit_token.this["agent"].scopes).query_metrics &&
      !one(scaleway_cockpit_token.this["agent"].scopes).query_logs &&
      !one(scaleway_cockpit_token.this["agent"].scopes).setup_alerts &&
      !one(scaleway_cockpit_token.this["agent"].scopes).write_traces &&
      !one(scaleway_cockpit_token.this["agent"].scopes).setup_metrics_rules &&
      !one(scaleway_cockpit_token.this["agent"].scopes).setup_logs_rules &&
      !one(scaleway_cockpit_token.this["agent"].scopes).query_traces
    )
    error_message = "A push-only token must send exactly its two scopes and the seven others false"
  }

  assert {
    condition = (
      scaleway_secret.token["agent"].name == "test-obs-agent" &&
      scaleway_secret.token["agent"].path == "/" &&
      contains(scaleway_secret.token["agent"].tags, "purpose=test")
    )
    error_message = "The Secret Manager copy must carry the name, default path and tags"
  }
}

run "secret_version_follows_token" {
  command = apply

  variables {
    tokens = {
      agent = { scopes = { write_logs = true } }
    }
    secret_manager = { path = "/obs" }
  }

  assert {
    condition = (
      scaleway_secret.token["agent"].path == "/obs" &&
      scaleway_secret_version.token["agent"].data_wo_version == parseint(substr(sha256("fr-par/66666666-2222-3333-4444-555555555555"), 0, 7), 16)
    )
    error_message = "The secret version number must be derived from the token id"
  }
}

run "secret_manager_opt_out" {
  command = apply

  variables {
    tokens = {
      agent = { scopes = { write_logs = true } }
    }
    secret_manager = { enabled = false }
  }

  expect_failures = [check.token_secret_exposed]

  assert {
    condition     = length(scaleway_secret.token) == 0 && length(scaleway_secret_version.token) == 0
    error_message = "No secret on opt-out"
  }

  assert {
    condition     = output.tokens["agent"].secret_id == null && nonsensitive(output.token_secret_keys["agent"]) == "mock-secret-key"
    error_message = "On opt-out the key is in token_secret_keys and the reference is null"
  }
}

run "alert_manager_sorted_contacts" {
  command = plan

  variables {
    alert_manager = {
      contact_emails          = ["b@example.com", "a@example.com"]
      preconfigured_alert_ids = ["rule-1"]
    }
  }

  assert {
    condition = (
      length(scaleway_cockpit_alert_manager.this) == 1 &&
      [for c in scaleway_cockpit_alert_manager.this["this"].contact_points : c.email] == ["a@example.com", "b@example.com"] &&
      contains(scaleway_cockpit_alert_manager.this["this"].preconfigured_alert_ids, "rule-1")
    )
    error_message = "The alert manager must send sorted contact points and the rule ids"
  }
}

# ------------------------------------------------------------------------------
# Outputs
# ------------------------------------------------------------------------------

run "outputs_default_hide_keys" {
  command = apply

  variables {
    project_id = "11111111-2222-3333-4444-555555555555"
    region     = "fr-par"
    data_sources = {
      l = { type = "logs", retention_days = 7 }
    }
    tokens = {
      agent = { scopes = { write_logs = true } }
    }
    alert_manager = { contact_emails = ["a@example.com"] }
  }

  assert {
    condition = (
      output.project_id == "11111111-2222-3333-4444-555555555555" &&
      output.region == "fr-par" &&
      output.data_sources["l"].push_url != "" &&
      output.data_sources["l"].retention_days == 7 &&
      output.tokens["agent"].secret_id == "fr-par/77777777-2222-3333-4444-555555555555" &&
      output.alert_manager_url == "https://alerts.example.invalid"
    )
    error_message = "Outputs must carry the data sources, the secret reference and the alert manager URL"
  }

  assert {
    condition     = length(nonsensitive(output.token_secret_keys)) == 0
    error_message = "token_secret_keys must be empty while Secret Manager is enabled"
  }

  assert {
    condition     = !contains(keys(output.tokens["agent"]), "secret_key")
    error_message = "tokens must not carry the key"
  }
}

run "outputs_null_without_resources" {
  command = apply

  assert {
    condition     = output.project_id == null && output.alert_manager_url == null && output.data_sources == {}
    error_message = "Nothing created: null project and alert manager URL, no data source"
  }
}

# ------------------------------------------------------------------------------
# Rejected inputs
# ------------------------------------------------------------------------------

run "reject_project_id" {
  command = plan
  variables { project_id = "my-project" }
  expect_failures = [var.project_id]
}

run "reject_region" {
  command = plan
  variables { region = "it-mil" }
  expect_failures = [var.region]
}

run "reject_name" {
  command = plan
  variables { name = "Obs_1" }
  expect_failures = [var.name]
}

run "reject_tag" {
  command = plan
  variables { tags = ["production"] }
  expect_failures = [var.tags]
}

run "reject_data_source_key" {
  command = plan
  variables {
    data_sources = { "Logs_1" = { type = "logs", retention_days = 7 } }
  }
  expect_failures = [var.data_sources]
}

run "reject_data_source_type" {
  command = plan
  variables {
    data_sources = { l = { type = "profiles", retention_days = 7 } }
  }
  expect_failures = [var.data_sources]
}

run "reject_retention_zero" {
  command = plan
  variables {
    data_sources = { l = { type = "logs", retention_days = 0 } }
  }
  expect_failures = [var.data_sources]
}

run "reject_retention_too_long" {
  command = plan
  variables {
    data_sources = { l = { type = "logs", retention_days = 2000 } }
  }
  expect_failures = [var.data_sources]
}

run "reject_retention_fraction" {
  command = plan
  variables {
    data_sources = { l = { type = "logs", retention_days = 7.5 } }
  }
  expect_failures = [var.data_sources]
}

run "reject_token_key" {
  command = plan
  variables {
    tokens = { "Agent_1" = { scopes = { write_logs = true } } }
  }
  expect_failures = [var.tokens]
}

run "reject_token_without_scope" {
  command = plan
  variables {
    tokens = { agent = { scopes = {} } }
  }
  expect_failures = [var.tokens]
}

run "reject_secret_path" {
  command = plan
  variables { secret_manager = { path = "observability" } }
  expect_failures = [var.secret_manager]
}

run "reject_contact_email" {
  command = plan
  variables { alert_manager = { contact_emails = ["not-an-email"] } }
  expect_failures = [var.alert_manager]
}

run "reject_duplicate_contact_email" {
  command = plan
  variables { alert_manager = { contact_emails = ["a@example.com", "a@example.com"] } }
  expect_failures = [var.alert_manager]
}

run "reject_empty_rule_id" {
  command = plan
  variables { alert_manager = { contact_emails = ["a@example.com"], preconfigured_alert_ids = [""] } }
  expect_failures = [var.alert_manager]
}

# ------------------------------------------------------------------------------
# Checks
# ------------------------------------------------------------------------------

run "check_mixed_scopes_warns" {
  command = plan
  variables {
    tokens = { both = { scopes = { query_logs = true, write_logs = true } } }
  }
  expect_failures = [check.token_scopes_mixed]
}

run "check_push_only_is_silent" {
  command = plan
  variables {
    tokens = { agent = { scopes = { write_logs = true } } }
  }
}

run "check_secret_exposed_warns" {
  command = plan
  variables {
    tokens         = { agent = { scopes = { write_logs = true } } }
    secret_manager = { enabled = false }
  }
  expect_failures = [check.token_secret_exposed]
}

run "check_secret_exposed_silent_without_tokens" {
  command = plan
  variables {
    secret_manager = { enabled = false }
  }
}

run "check_no_contact_point_warns" {
  command = plan
  variables {
    alert_manager = {}
  }
  expect_failures = [check.alert_manager_no_contact_point]
}

run "check_contact_point_is_silent" {
  command = plan
  variables {
    alert_manager = { contact_emails = ["a@example.com"] }
  }
}
