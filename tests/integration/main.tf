# Integration fixture (terraform-testing): applies the module to a real
# Scaleway account. Run by run.sh, never by `tofu test`; names carry a unique
# run suffix so leftovers of an aborted run never collide with the next one.
# Scenario: a metrics and a logs data source (1 day), a push-only and a query
# token copied to Secret Manager, the alert manager with a reserved contact.
# run.sh refuses to start unless the project's alert manager is pristine.

variable "suffix" {
  description = "Unique run suffix, appended to every name."
  type        = string
}

variable "alert_contact_email" {
  description = "E-mail of the contact point. A reserved address (example.com has a null MX), so nobody is mailed."
  type        = string
  default     = "alerts@example.com"
}

data "scaleway_cockpit_preconfigured_alert" "this" {}

locals {
  # One Cockpit rule, the product the module itself uses.
  alert_ids = slice([for a in data.scaleway_cockpit_preconfigured_alert.this.alerts : a.preconfigured_rule_id if a.product_name == "Cockpit"], 0, 1)
}

module "observability" {
  source = "../.."

  name = "tfmod-observability-it-${var.suffix}"
  tags = ["purpose=module-test"]

  data_sources = {
    logs    = { type = "logs", retention_days = 1 }
    metrics = { type = "metrics", retention_days = 1 }
  }

  tokens = {
    agent  = { scopes = { write_logs = true, write_metrics = true } }
    reader = { scopes = { query_logs = true } }
  }

  secret_manager = { path = "/tfmod-observability-it" }

  alert_manager = {
    contact_emails          = [var.alert_contact_email]
    preconfigured_alert_ids = local.alert_ids
  }
}
