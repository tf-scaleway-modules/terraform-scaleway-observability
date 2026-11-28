# One logs data source and one push-only token whose key is copied to Secret Manager.
module "observability" {
  source = "../.."

  name = "example-obs"

  data_sources = {
    logs = { type = "logs", retention_days = 7 }
  }

  tokens = {
    agent = { scopes = { write_logs = true } }
  }
}
