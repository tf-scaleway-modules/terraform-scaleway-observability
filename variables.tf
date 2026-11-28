# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              INPUT VARIABLES                                 ║
# ║                                                                              ║
# ║  Configurable parameters for the Scaleway Cockpit of one project.            ║
# ║  Variables are organized by theme with validation.                           ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# ==============================================================================
# Project and Location
# ==============================================================================

variable "project_id" {
  description = "Scaleway Project ID (UUID) whose Cockpit is configured. `null` uses the default project of the provider configuration; the project actually used is exposed by the `project_id` output once a resource exists."
  type        = string
  default     = null

  validation {
    condition     = var.project_id == null || can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.project_id))
    error_message = "Project ID must be a valid UUID format."
  }
}

variable "region" {
  description = "Scaleway region of the Cockpit resources and of the Secret Manager secrets: `fr-par`, `nl-ams` or `pl-waw`. `null` uses the region of the provider configuration. Changing it recreates everything."
  type        = string
  default     = null

  validation {
    condition     = var.region == null || contains(["fr-par", "nl-ams", "pl-waw"], var.region)
    error_message = "Region must be one of: fr-par, nl-ams, pl-waw (the regions where Cockpit is offered)."
  }
}

# ==============================================================================
# Naming
# ==============================================================================

variable "name" {
  description = "Prefix of every generated name (`<name>-<key>` for data sources and tokens). Lowercase letters, numbers and hyphens, 3 to 63 characters, starting with a letter."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,61}[a-z0-9]$", var.name))
    error_message = "Name must be 3-63 characters: lowercase letters, numbers and hyphens, starting with a letter and not ending with a hyphen."
  }
}

variable "tags" {
  description = "Tags as `key=value` strings, applied to the Secret Manager secrets only (Cockpit resources have no tags)."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for t in var.tags : can(regex("^[^=\\s]+=[^=\\s]*$", t))])
    error_message = "Each tag must be in key=value form, for example purpose=monitoring."
  }
}

# ==============================================================================
# Data sources
# ==============================================================================

variable "data_sources" {
  description = <<-EOT
    Custom Cockpit data sources by key. `type` is `metrics`, `logs` or `traces`; `retention_days` is a whole number of days
    from 1 to 1825 (the accepted minimum and maximum per type are set by Scaleway, see `scw cockpit config`); `name`
    defaults to `<name>-<key>`. Irreversible edits: lowering `retention_days` drops the data older than the new retention at
    once; the name is ignored after creation (`ignore_changes`), also an explicit `name` set later, so a rename needs
    `-replace`; a `type` change or `-replace` replaces the source and drops its stored data.
  EOT
  type = map(object({
    type           = string
    retention_days = number
    name           = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for k in keys(var.data_sources) : can(regex("^[a-z][a-z0-9-]{0,30}[a-z0-9]?$", k))])
    error_message = "Data source keys must be lowercase letters, numbers and hyphens, start with a letter, and be at most 32 characters."
  }

  validation {
    condition     = alltrue([for v in values(var.data_sources) : contains(["metrics", "logs", "traces"], v.type)])
    error_message = "Data source type must be one of: metrics, logs, traces."
  }

  validation {
    condition     = alltrue([for v in values(var.data_sources) : v.retention_days == floor(v.retention_days)])
    error_message = "retention_days must be a whole number of days."
  }

  validation {
    condition     = alltrue([for v in values(var.data_sources) : v.retention_days >= 1 && v.retention_days <= 1825])
    error_message = "retention_days must be between 1 and 1825."
  }
}

# ==============================================================================
# Tokens and Secret Manager
# ==============================================================================

variable "tokens" {
  description = <<-EOT
    Cockpit tokens by key. Tokens are project and region wide (a scope is per data type, not per data source). `scopes`
    is required and every flag defaults to `false`; at least one must be `true` (the provider would otherwise grant
    write_metrics and write_logs silently). Prefer push-only tokens for agents and query-only tokens for readers. `name`
    defaults to `<name>-<key>`. Every token argument is ForceNew: any change of the name or of a scope replaces the token,
    invalidates the old secret key and rotates its Secret Manager copy.
  EOT
  type = map(object({
    name = optional(string)
    scopes = object({
      query_metrics       = optional(bool, false)
      write_metrics       = optional(bool, false)
      setup_metrics_rules = optional(bool, false)
      query_logs          = optional(bool, false)
      write_logs          = optional(bool, false)
      setup_logs_rules    = optional(bool, false)
      setup_alerts        = optional(bool, false)
      query_traces        = optional(bool, false)
      write_traces        = optional(bool, false)
    })
  }))
  default = {}

  validation {
    condition     = alltrue([for k in keys(var.tokens) : can(regex("^[a-z][a-z0-9-]{0,30}[a-z0-9]?$", k))])
    error_message = "Token keys must be lowercase letters, numbers and hyphens, start with a letter, and be at most 32 characters."
  }

  validation {
    condition     = alltrue([for v in values(var.tokens) : anytrue(values(v.scopes))])
    error_message = "Every token needs at least one scope set to true."
  }
}

variable "secret_manager" {
  description = "Secret Manager copy of the token secret keys. `enabled` (default `true`) creates one secret per token and sends the key through write-only data_wo; `false` is an explicit opt-out that exposes the keys in the sensitive `token_secret_keys` output (they are in the state either way). `path` is the secret path and must start with `/`."
  type = object({
    enabled = optional(bool, true)
    path    = optional(string, "/")
  })
  default = {}

  validation {
    condition     = startswith(var.secret_manager.path, "/")
    error_message = "secret_manager.path must start with /."
  }
}

# ==============================================================================
# Alert manager
# ==============================================================================

variable "alert_manager" {
  description = <<-EOT
    Alert manager of the project and region; `null` (default) does not manage it. `contact_emails` are e-mail contact
    points; `preconfigured_alert_ids` enables preconfigured alert rules (see the `scaleway_cockpit_preconfigured_alert`
    data source). The alert manager is a singleton of the project: creating it adopts an already enabled one, and setting
    this input back to `null` or destroying the module deletes EVERY e-mail contact point of the project and region (not
    only those created here) and disables alerting project-wide. Manage it from one configuration only.
  EOT
  type = object({
    contact_emails          = optional(list(string), [])
    preconfigured_alert_ids = optional(set(string), [])
  })
  default = null

  validation {
    condition     = var.alert_manager == null || alltrue([for e in var.alert_manager.contact_emails : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", e))])
    error_message = "contact_emails must be valid e-mail addresses."
  }

  validation {
    condition     = var.alert_manager == null || length(var.alert_manager.contact_emails) == length(distinct(var.alert_manager.contact_emails))
    error_message = "contact_emails must not contain duplicates."
  }

  validation {
    condition     = var.alert_manager == null || alltrue([for i in var.alert_manager.preconfigured_alert_ids : length(i) > 0])
    error_message = "preconfigured_alert_ids must not contain an empty id."
  }
}
