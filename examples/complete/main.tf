# Real-account scenario (names prefixed tfmod-observability-it): the three data
# source types, a push-only agent token, a query-only reader token and the alert
# manager. The alert manager is shared by the whole project: apply this example
# only on a project where it is disabled with no contact point (TESTING.md).

variable "alert_contact_email" {
  description = "E-mail of the alert contact point. A reserved address (example.com has a null MX) so nobody is mailed."
  type        = string
  default     = "alerts@example.com"
}

data "scaleway_cockpit_preconfigured_alert" "this" {}

module "observability" {
  source = "../.."

  name = "tfmod-observability-it"
  tags = ["purpose=module-test"]

  data_sources = {
    metrics = { type = "metrics", retention_days = 31 }
    logs    = { type = "logs", retention_days = 7 }
    traces  = { type = "traces", retention_days = 7 }
  }

  tokens = {
    agent = {
      scopes = { write_metrics = true, write_logs = true, write_traces = true }
    }
    reader = {
      scopes = { query_metrics = true, query_logs = true, query_traces = true }
    }
  }

  secret_manager = { path = "/tfmod-observability-it" }

  alert_manager = {
    contact_emails = [var.alert_contact_email]
    # One Cockpit rule of the catalogue.
    preconfigured_alert_ids = slice([for a in data.scaleway_cockpit_preconfigured_alert.this.alerts : a.preconfigured_rule_id if a.product_name == "Cockpit"], 0, 1)
  }
}
