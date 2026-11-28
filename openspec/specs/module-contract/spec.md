# module-contract Specification

## Purpose
Tool and provider floors, input and output contract, validation, secret exposure rules and the guarded real-account run.

## Requirements

### Requirement: Supported tool and provider versions
The module SHALL declare `required_version = ">= 1.11.0"` and the provider `scaleway/scaleway` with version constraint `~> 2.93` in `versions.tf`; write-only `data_wo` of `scaleway_secret_version` needs 1.11, and 2.93 is the provider version whose schema was read and exercised. Both OpenTofu and Terraform SHALL accept the module at that floor and no OpenTofu-only construct is used.

#### Scenario: Older OpenTofu or Terraform
- **WHEN** the module is initialised with OpenTofu or Terraform older than 1.11.0
- **THEN** initialisation fails on the `required_version` constraint

#### Scenario: Provider constraint
- **WHEN** the module is initialised
- **THEN** the `scaleway/scaleway` provider is selected within `~> 2.93`

#### Scenario: Terraform consumer
- **WHEN** the module and each example under `examples/` are initialised with `terraform init -backend=false` and checked with `terraform validate`
- **THEN** validation succeeds, exactly as with OpenTofu

### Requirement: No provider or backend configuration
The module SHALL NOT contain a `provider` block or a `backend` block and SHALL NOT call a CLI; only the examples and the integration fixture declare a provider, each in its own `providers.tf`.

#### Scenario: Caller owns the provider
- **WHEN** a caller uses the module
- **THEN** the Scaleway provider configuration comes from the caller and the module only declares `required_providers`

### Requirement: Inputs, types and defaults
The module SHALL expose exactly eight inputs: `project_id`, `region`, `name`, `tags`, `data_sources`, `tokens`, `secret_manager`, `alert_manager`. Only `name` is required. Every input has a `type` (no `any`) and a `description`. Defaults: `project_id` and `region` `null`, `tags` `[]`, `data_sources` and `tokens` `{}`, `secret_manager` `{}` (enabled, path `/`), `alert_manager` `null`.

#### Scenario: Only the name set
- **WHEN** the caller sets only `name`
- **THEN** the plan creates no Cockpit resource and no secret

#### Scenario: Missing name
- **WHEN** the caller omits `name`
- **THEN** the configuration is rejected because the variable has no value

### Requirement: Project and region validation
`project_id` SHALL be `null` (provider default project) or a UUID. `region` SHALL be `null` (provider default region) or one of `fr-par`, `nl-ams`, `pl-waw`, the regions where Cockpit answers.

#### Scenario: Project id not a UUID
- **WHEN** `project_id = "my-project"`
- **THEN** the plan is rejected with a message asking for a UUID

#### Scenario: Region without Cockpit
- **WHEN** `region = "it-mil"`
- **THEN** the plan is rejected naming the three accepted regions

### Requirement: Name and tags validation
`name` SHALL match `^[a-z][a-z0-9-]{1,61}[a-z0-9]$`. Every `tags` entry SHALL be `key=value`.

#### Scenario: Invalid name
- **WHEN** `name = "Obs_1"`
- **THEN** the plan is rejected with the pattern in the message

#### Scenario: Tag without equals sign
- **WHEN** `tags = ["production"]`
- **THEN** the plan is rejected asking for `key=value`

### Requirement: Secret Manager settings
`secret_manager.path` SHALL start with `/`. `secret_manager.enabled` defaults to `true`.

#### Scenario: Relative path
- **WHEN** `secret_manager = { path = "observability" }`
- **THEN** the plan is rejected asking for a path starting with `/`

### Requirement: Outputs
The module SHALL expose six outputs, each with a `description`: `project_id`, `region`, `data_sources`, `tokens`, `token_secret_keys` and `alert_manager_url`. No output echoes an input. `token_secret_keys` SHALL be `sensitive`.

#### Scenario: Outputs of a configured module
- **WHEN** the module creates one data source, one token and the alert manager
- **THEN** `data_sources`, `tokens` and `alert_manager_url` are populated and `token_secret_keys` is `{}`

### Requirement: Secrets never in outputs by default
The Cockpit token secret key SHALL NOT appear in any output while `secret_manager.enabled = true`. `DEVIATION(terraform-security)`: the key does land in state (sensitive) because the provider has no write-only form; `SECURITY.md` lists it in the "what lands in state" table with the mitigations.

#### Scenario: Default outputs
- **WHEN** tokens exist and Secret Manager is enabled
- **THEN** `token_secret_keys` is `{}` and `tokens` carries `secret_id` and `secret_name` only

### Requirement: Real-account run guards the shared alert manager
The integration run SHALL abort before creating anything unless the project's alert manager is disabled with zero contact points, re-check right before apply, and fail unless the project is back in that state after destroy. The token key SHALL be searched with the real secret read from Secret Manager (allowed only at the state's `scaleway_cockpit_token.secret_key` and the plan's prior state), never with a random sentinel. No real recipient is used (`alerts@example.com`).

#### Scenario: Alert manager already enabled
- **WHEN** the sandbox alert manager is enabled or has a contact point
- **THEN** `run.sh` aborts before any create and touches nothing

#### Scenario: Not restored after destroy
- **WHEN** the alert manager is enabled or has a contact point after destroy
- **THEN** the run fails

### Requirement: Empty second plan
After a successful apply, a second plan with the same inputs SHALL be empty.

#### Scenario: Second plan
- **WHEN** the real-account run applies the complete example and plans again
- **THEN** `plan -detailed-exitcode` exits 0
