# access Specification

## Purpose
Least-privilege Cockpit tokens, their rotation on replacement and the Secret Manager copy of the keys.

## Requirements

### Requirement: Least-privilege tokens
The module SHALL create one `scaleway_cockpit_token` per entry of `tokens`, named `coalesce(name, "<name>-<key>")`, sending all nine scope flags (`query_metrics`, `write_metrics`, `setup_metrics_rules`, `query_logs`, `write_logs`, `setup_logs_rules`, `setup_alerts`, `query_traces`, `write_traces`), each `false` unless set. At least one flag SHALL be `true`.

#### Scenario: Push-only agent token
- **WHEN** a token sets `scopes = { write_metrics = true, write_logs = true }`
- **THEN** the token is planned with exactly those two scopes and the other seven `false`

#### Scenario: No scope
- **WHEN** a token sets `scopes = {}`
- **THEN** the plan is rejected because the provider would otherwise grant `write_metrics` and `write_logs` silently

#### Scenario: Invalid token key
- **WHEN** a token key is `"Agent_1"`
- **THEN** the plan is rejected with the key pattern

### Requirement: Token replacement rotates the secret
Every token argument is ForceNew in the provider; the module SHALL document that any change of `name` or of a scope replaces the token and gives it a new secret key, and SHALL rotate the Secret Manager copy with it.

#### Scenario: Scope added
- **WHEN** an existing token gains `query_logs = true`
- **THEN** the plan shows the token replaced and the secret version replaced

### Requirement: Secret Manager copy
When `secret_manager.enabled = true` (default) the module SHALL create, per token, one `scaleway_secret` (name `<token name>`, `path`, `tags`) and one `scaleway_secret_version` whose value is sent through write-only `data_wo` with `data_wo_version = parseint(substr(sha256(token id), 0, 7), 16)`, so a replaced token produces a new version.

#### Scenario: Copy created
- **WHEN** one token exists and Secret Manager is enabled
- **THEN** one secret and one version are planned and `tokens["<key>"].secret_id` is set

#### Scenario: Copy absent after opt-out
- **WHEN** `secret_manager = { enabled = false }`
- **THEN** no secret is planned, `tokens["<key>"].secret_id` is `null` and `token_secret_keys` carries the keys

### Requirement: Token secret opt-out is explicit and warned
`token_secret_keys` SHALL be `{}` unless `secret_manager.enabled = false`. A `check` named `token_secret_exposed` SHALL warn when tokens exist and `secret_manager.enabled = false`. `DEVIATION(terraform-security)`: the sensitive output exists only for this opt-out.

#### Scenario: Opt-out warning
- **WHEN** tokens exist and `secret_manager = { enabled = false }`
- **THEN** the check `token_secret_exposed` warns

#### Scenario: No warning by default
- **WHEN** tokens exist and Secret Manager is enabled
- **THEN** the check raises no warning

### Requirement: Mixed-scope warning
A `check` named `token_scopes_mixed` SHALL warn when one token has both a `query_*` and a `write_*` scope.

#### Scenario: Query and write
- **WHEN** a token sets `query_logs = true` and `write_logs = true`
- **THEN** the check warns

#### Scenario: Push-only
- **WHEN** a token sets only `write_logs = true`
- **THEN** the check raises no warning

### Requirement: Token outputs
The output `tokens` SHALL be a map keyed like the input with `id`, `name`, `secret_id` and `secret_name` (the last two `null` when Secret Manager is disabled).

#### Scenario: Reference only
- **WHEN** a token exists with Secret Manager enabled
- **THEN** `tokens["<key>"]` has no secret key attribute
