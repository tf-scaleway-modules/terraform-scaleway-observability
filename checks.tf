# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              PLAN-TIME CHECKS                                ║
# ║                                                                              ║
# ║  Warnings for legal but risky configurations. They never block the plan.     ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

check "token_scopes_mixed" {
  assert {
    condition = alltrue([
      for t in values(var.tokens) :
      !(anytrue([t.scopes.query_metrics, t.scopes.query_logs, t.scopes.query_traces]) &&
      anytrue([t.scopes.write_metrics, t.scopes.write_logs, t.scopes.write_traces]))
    ])
    error_message = "A token has both a query_* and a write_* scope: a leaked key could read and write. Use a push-only token for agents and a query-only token for readers."
  }
}

check "token_secret_exposed" {
  assert {
    condition     = var.secret_manager.enabled || length(var.tokens) == 0
    error_message = "secret_manager.enabled = false: the token keys are exposed through the sensitive token_secret_keys output (and are in the state). Keep the Secret Manager copy unless you distribute the keys yourself."
  }
}

check "alert_manager_no_contact_point" {
  assert {
    condition     = var.alert_manager == null || length(var.alert_manager.contact_emails) > 0
    error_message = "The alert manager has no contact point: alerts would reach nobody. Set alert_manager.contact_emails."
  }
}
