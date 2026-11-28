<p align="center">
  <img src="https://raw.githubusercontent.com/tf-scaleway-modules/.github/main/profile/assets/modules/tf-scaleway-observability-logo.png" alt="TF Scaleway Observability" width="600">
</p>

# Scaleway Cockpit Terraform Module

[![License: Apache 2.0][apache-shield]][apache]
[![OpenTofu | Terraform >= 1.11][terraform-badge]][terraform-url]
[![Scaleway provider ~> 2.93][scaleway-badge]][scaleway-url]
[![Latest release][release-badge]][release-url]

A Terraform/OpenTofu module for the Scaleway Cockpit of one project: custom metrics, logs and traces data sources with an explicit retention, least-privilege tokens whose secret key is copied to Secret Manager, and an optional alert manager with contact points and preconfigured alert rules.

## Features

- **Custom data sources**: metrics, logs and traces with a mandatory `retention_days`; the push URLs are outputs
- **Least-privilege tokens**: the nine scopes default to `false` and at least one is required (the provider would otherwise grant `write_metrics` and `write_logs` silently); push-only tokens for agents, query-only tokens for readers
- **Secret Manager copy**: each token key is copied to a secret through write-only `data_wo`; the outputs carry the secret reference, never the key
- **Optional alert manager**: contact points and preconfigured alert rules, off unless `alert_manager` is set
- **Plan-time guards**: validations and warning checks (`token_scopes_mixed`, `token_secret_exposed`, `alert_manager_no_contact_point`)

Not covered (provider v2.93.0 has no such resource or only an insecure one): Grafana users, exporters, the deprecated `scaleway_cockpit` and `scaleway_cockpit_plan`. Scaleway's own product data sources are not managed.

## Quick Start

### Prerequisites

- OpenTofu >= 1.11.0 or Terraform >= 1.11.0
- A Scaleway account with API credentials configured for the `scaleway/scaleway` provider (`~> 2.93`)

### Logs data source and a push-only agent token

```hcl
module "observability" {
  source = "git::https://github.com/tf-scaleway-modules/terraform-scaleway-observability.git?ref=v1.0.0"

  name = "my-obs"

  data_sources = {
    logs = { type = "logs", retention_days = 7 }
  }

  tokens = {
    agent = { scopes = { write_logs = true } }
  }
}
```

The agent reads its key from the Secret Manager secret `tokens["agent"].secret_name` (path `/` by default) and sends it in the `X-Token` header to `data_sources["logs"].push_url`.

### Query token and alert manager

```hcl
module "observability" {
  source = "git::https://github.com/tf-scaleway-modules/terraform-scaleway-observability.git?ref=v1.0.0"

  name = "my-obs"

  data_sources = {
    metrics = { type = "metrics", retention_days = 31 }
  }

  tokens = {
    reader = { scopes = { query_metrics = true } }
  }

  alert_manager = {
    contact_emails = ["ops@example.org"]
  }
}
```

## Inputs and outputs

| Input | Purpose |
|-------|---------|
| `name` | Prefix of every generated name (`<name>-<key>`) |
| `data_sources` | Map of custom data sources: `type` (`metrics`, `logs`, `traces`), `retention_days` (1 to 1825), optional `name` |
| `tokens` | Map of tokens: `scopes` (nine flags, all `false` by default, one required), optional `name` |
| `secret_manager` | `enabled` (default `true`), `path` (default `/`) of the Secret Manager copy of the keys |
| `alert_manager` | `null` (default) or `contact_emails` and `preconfigured_alert_ids` |
| `project_id`, `region`, `tags` | Project and region (`fr-par`, `nl-ams`, `pl-waw`; `null` uses the provider defaults), `key=value` tags for the secrets |

Outputs: `project_id`, `region`, `data_sources` (`id`, `name`, `type`, `retention_days`, `url`, `push_url`), `tokens` (`id`, `name`, `secret_id`, `secret_name`), `token_secret_keys` (sensitive, empty unless `secret_manager.enabled = false`), `alert_manager_url`.

## Destructive edits and rotation

- **Tokens**: every token argument is ForceNew. Any change of a name or of a scope replaces the token, invalidates the old key and rotates the Secret Manager copy (a new secret version): consumers must read the secret again.
- **Data sources**: lowering `retention_days` drops the data older than the new retention at once and irreversibly. `name` is ignored after creation (`ignore_changes`), also an explicit `name` set later, so editing the module `name` never destroys stored data; a deliberate rename needs `tofu apply -replace=...`, which drops the stored data. A `type` change replaces the source and drops its data too.
- **Alert manager**: it is a singleton of the project and region. Creating it adopts an already enabled one. Setting `alert_manager = null` or destroying the module deletes **every** e-mail contact point of the project and region (not only those created by the module) and disables alerting project-wide. Manage it from one configuration only.
- The accepted retention range per type is set by Scaleway (`scw cockpit config`); an out-of-range value is rejected by the API at apply.

## What lands in state

The Cockpit token `secret_key` is in the state (sensitive): the provider has no write-only form and the ephemeral token resource is deleted when the run ends, so it cannot serve a persistent token (`DEVIATION(terraform-security)`, listed in [SECURITY.md](SECURITY.md)). The Secret Manager copy uses write-only `data_wo` and adds no second entry. Contact e-mail addresses are in the state too. Store the state encrypted with restricted access. A saved plan file may hold write-only values in provider-private data: treat it as a secret.

## Examples

- [Minimal](./examples/minimal/) - a logs data source and a push-only token
- [Complete](./examples/complete/) - the three data source types, an agent and a reader token, the alert manager

## Compatibility

Records what was applied against a real account before each release (see [TESTING.md](TESTING.md)).

| Module | OpenTofu | Terraform | Provider | Examples applied |
|--------|----------|-----------|----------|------------------|
| 1.0.0 | 1.13.10 (validate, unit tests, integration, example); Terraform 1.17.2 validates the module, examples and fixture | 1.17.2 (validate only) | 2.93.0 | Applied 2026-11-28 in fr-par: integration fixture `owner` (metrics and logs sources at 1 day, push-only and query tokens copied to Secret Manager, alert manager with one contact point and one preconfigured rule; log line pushed and read back, 403 on the crossed operations, empty second plan, destroyed, alert manager back to disabled with no contact point, no leftover) and `examples/complete` (three source types, two tokens, alert manager; empty second plan, destroyed, no leftover). `least` mode, `nl-ams`/`pl-waw`, `secret_manager.enabled = false` and metrics ingestion untested against a real account |

## Testing

See [TESTING.md](TESTING.md): `mise run test` (unit), `mise run test-integration` (real account; it refuses to run unless the project's alert manager is disabled with no contact point).

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.11.0 |
| <a name="requirement_scaleway"></a> [scaleway](#requirement\_scaleway) | ~> 2.93 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_scaleway"></a> [scaleway](#provider\_scaleway) | ~> 2.93 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [scaleway_cockpit_alert_manager.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/cockpit_alert_manager) | resource |
| [scaleway_cockpit_source.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/cockpit_source) | resource |
| [scaleway_cockpit_token.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/cockpit_token) | resource |
| [scaleway_secret.token](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/secret) | resource |
| [scaleway_secret_version.token](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/secret_version) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_alert_manager"></a> [alert\_manager](#input\_alert\_manager) | Alert manager of the project and region; `null` (default) does not manage it. `contact_emails` are e-mail contact<br/>points; `preconfigured_alert_ids` enables preconfigured alert rules (see the `scaleway_cockpit_preconfigured_alert`<br/>data source). The alert manager is a singleton of the project: creating it adopts an already enabled one, and setting<br/>this input back to `null` or destroying the module deletes EVERY e-mail contact point of the project and region (not<br/>only those created here) and disables alerting project-wide. Manage it from one configuration only. | <pre>object({<br/>    contact_emails          = optional(list(string), [])<br/>    preconfigured_alert_ids = optional(set(string), [])<br/>  })</pre> | `null` | no |
| <a name="input_data_sources"></a> [data\_sources](#input\_data\_sources) | Custom Cockpit data sources by key. `type` is `metrics`, `logs` or `traces`; `retention_days` is a whole number of days<br/>from 1 to 1825 (the accepted minimum and maximum per type are set by Scaleway, see `scw cockpit config`); `name`<br/>defaults to `<name>-<key>`. Irreversible edits: lowering `retention_days` drops the data older than the new retention at<br/>once; the name is ignored after creation (`ignore_changes`), also an explicit `name` set later, so a rename needs<br/>`-replace`; a `type` change or `-replace` replaces the source and drops its stored data. | <pre>map(object({<br/>    type           = string<br/>    retention_days = number<br/>    name           = optional(string)<br/>  }))</pre> | `{}` | no |
| <a name="input_name"></a> [name](#input\_name) | Prefix of every generated name (`<name>-<key>` for data sources and tokens). Lowercase letters, numbers and hyphens, 3 to 63 characters, starting with a letter. | `string` | n/a | yes |
| <a name="input_project_id"></a> [project\_id](#input\_project\_id) | Scaleway Project ID (UUID) whose Cockpit is configured. `null` uses the default project of the provider configuration; the project actually used is exposed by the `project_id` output once a resource exists. | `string` | `null` | no |
| <a name="input_region"></a> [region](#input\_region) | Scaleway region of the Cockpit resources and of the Secret Manager secrets: `fr-par`, `nl-ams` or `pl-waw`. `null` uses the region of the provider configuration. Changing it recreates everything. | `string` | `null` | no |
| <a name="input_secret_manager"></a> [secret\_manager](#input\_secret\_manager) | Secret Manager copy of the token secret keys. `enabled` (default `true`) creates one secret per token and sends the key through write-only data\_wo; `false` is an explicit opt-out that exposes the keys in the sensitive `token_secret_keys` output (they are in the state either way). `path` is the secret path and must start with `/`. | <pre>object({<br/>    enabled = optional(bool, true)<br/>    path    = optional(string, "/")<br/>  })</pre> | `{}` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags as `key=value` strings, applied to the Secret Manager secrets only (Cockpit resources have no tags). | `list(string)` | `[]` | no |
| <a name="input_tokens"></a> [tokens](#input\_tokens) | Cockpit tokens by key. Tokens are project and region wide (a scope is per data type, not per data source). `scopes`<br/>is required and every flag defaults to `false`; at least one must be `true` (the provider would otherwise grant<br/>write\_metrics and write\_logs silently). Prefer push-only tokens for agents and query-only tokens for readers. `name`<br/>defaults to `<name>-<key>`. Every token argument is ForceNew: any change of the name or of a scope replaces the token,<br/>invalidates the old secret key and rotates its Secret Manager copy. | <pre>map(object({<br/>    name = optional(string)<br/>    scopes = object({<br/>      query_metrics       = optional(bool, false)<br/>      write_metrics       = optional(bool, false)<br/>      setup_metrics_rules = optional(bool, false)<br/>      query_logs          = optional(bool, false)<br/>      write_logs          = optional(bool, false)<br/>      setup_logs_rules    = optional(bool, false)<br/>      setup_alerts        = optional(bool, false)<br/>      query_traces        = optional(bool, false)<br/>      write_traces        = optional(bool, false)<br/>    })<br/>  }))</pre> | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_alert_manager_url"></a> [alert\_manager\_url](#output\_alert\_manager\_url) | URL of the alert manager, null when `alert_manager` is null. |
| <a name="output_data_sources"></a> [data\_sources](#output\_data\_sources) | Custom data sources by key: `id`, `name`, `type`, `retention_days`, `url` and `push_url` (endpoints, not secrets). |
| <a name="output_project_id"></a> [project\_id](#output\_project\_id) | The ID of the Scaleway project of the Cockpit resources (the `project_id` input when set, else the provider default project read from a created resource; null when nothing is created). |
| <a name="output_region"></a> [region](#output\_region) | The region of the Cockpit resources (the `region` input when set, else the provider default region read from a created resource; null when nothing is created). |
| <a name="output_token_secret_keys"></a> [token\_secret\_keys](#output\_token\_secret\_keys) | Token secret keys by key, sensitive. Empty unless `secret_manager.enabled` is false (explicit opt-out: the keys are then your responsibility). |
| <a name="output_tokens"></a> [tokens](#output\_tokens) | Tokens by key: `id`, `name` and the Secret Manager reference of the key (`secret_id`, `secret_name`; null when `secret_manager.enabled` is false). Never the key itself. |
<!-- END_TF_DOCS -->

## License

Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE) for details.

Copyright 2026 - This module is independently maintained and not affiliated with Scaleway.

## Disclaimer

This module is provided "as is" without warranty of any kind. Always test in non-production environments first.

[apache-shield]: https://img.shields.io/badge/License-Apache%202.0-blue
[apache]: https://opensource.org/licenses/Apache-2.0
[terraform-badge]: https://img.shields.io/badge/OpenTofu%20%7C%20Terraform-%E2%89%A5%201.11-7B42BC
[terraform-url]: https://opentofu.org
[scaleway-badge]: https://img.shields.io/badge/Scaleway%20provider-~%3E%202.93-4F0599
[scaleway-url]: https://registry.terraform.io/providers/scaleway/scaleway/latest
[release-badge]: https://img.shields.io/github/v/release/tf-scaleway-modules/terraform-scaleway-observability?sort=semver&logo=github
[release-url]: https://github.com/tf-scaleway-modules/terraform-scaleway-observability/releases
