locals {
  data_sources = {
    for k, v in var.data_sources : k => merge(v, { name = coalesce(v.name, "${var.name}-${k}") })
  }

  tokens = {
    for k, v in var.tokens : k => merge(v, { name = coalesce(v.name, "${var.name}-${k}") })
  }

  secrets = var.secret_manager.enabled ? local.tokens : {}

  alert_manager = var.alert_manager == null ? {} : { this = var.alert_manager }
}
