# Security

## Reporting a vulnerability

Do not open a public issue. Report it privately through
[GitHub private vulnerability reporting](https://github.com/tf-scaleway-modules/terraform-scaleway-observability/security/advisories/new).
See the [organization security policy](https://github.com/tf-scaleway-modules/.github/blob/main/SECURITY.md)
for scope and response times.

## What lands in state

| Item | In state | In plan file | Mitigation |
|------|----------|--------------|------------|
| Cockpit token `secret_key` (`scaleway_cockpit_token`) | **Yes (sensitive)**: the resource has no write-only argument (`grep WriteOnly internal/services/cockpit/*.go`, provider v2.93.0) and the provider's ephemeral `scaleway_cockpit_token` resource creates a token per run and deletes it when the run ends, so it cannot serve a persistent token | Yes (sensitive) | `DEVIATION(terraform-security)`. Encrypt the state, restrict access; consumers read the key from Secret Manager, not from the state. The key is never an output while `secret_manager.enabled = true` |
| Secret Manager copy of the key | No (`scaleway_secret_version.data_wo` is write-only) | No value (treat a saved plan file as a secret anyway) | Provider-private data of a saved plan file may hold write-only values: never persist or upload plan files |
| `token_secret_keys` output | Yes (sensitive), empty unless `secret_manager.enabled = false` | Yes | Explicit opt-out, warned by the `token_secret_exposed` check |
| `data_wo_version` (derived from the token id) | Yes (a number) | Yes | None needed |
| `contact_emails` | Yes (e-mail addresses, personal data) | Yes | Use role mailboxes; state access is restricted |
| Data source ids, URLs, `push_url`, retention | Yes (endpoints, not secrets) | Yes | None needed |
| Alert manager URL, preconfigured alert ids | Yes | Yes | None needed |

State must be stored encrypted with restricted access. `*.tfstate*`, `*.tfvars` and plan files must never be committed.

## Token scopes

Tokens are project and region wide (Cockpit scopes are per data type, a token is not bound to one data source). All nine
scopes default to `false` and at least one is required; the provider's own default (`write_metrics`, `write_logs`) is
never relied on. Use push-only tokens for agents and query-only tokens for readers; a token with both a `query_*` and a
`write_*` scope raises the `token_scopes_mixed` warning. A scope or name change replaces the token and rotates its secret.

## Least privilege for the integration test

The `least` mode of `tests/integration/run.sh` uses keys limited to what the fixture touches, scoped to the sandbox
project: IAM permission sets `ObservabilityFullAccess` and `SecretManagerFullAccess` (names verified with
`scw iam permission-set list` on 2026-11-28; `ObservabilityReadOnly`, `SecretManagerSecretAccess`, `SecretManagerSecretWrite`,
`SecretManagerSecretCreate` and `SecretManagerSecretDelete` exist and the narrowest working set is settled in Phase C).
Until the least-privilege keys exist the mode prints `SKIPPED`. The CI keys (`SCW_*` and `SCW_*_LEAST`) are secrets of the
GitHub environment `scaleway-sandbox` (restricted to `main` and `v*` tags), which only the `integration` workflow declares, and to the
sandbox project, rotated at least yearly, and never printed or passed on a command line. The fixture contact point is
`alerts@example.com` (reserved domain, null MX): no real person is e-mailed.
