## Context

New module in the `scaleway-*` family (reference architecture `scaleway-redis` / `scaleway-gen-ai`): `variables.tf` is the whole input contract, preconditions on resources, `checks.tf` for warnings, mock-provider unit tests, two examples, a real-account fixture. Standards applied: `quality-simplicity`, `quality-efficiency`, `quality-security`, `quality-production-readiness`, `terraform-providers` (`~>` floor), `terraform-security` (write-only, state table, checks, least privilege), `terraform-variables`, `terraform-outputs`, `terraform-versioning` (initial 1.0.0), `terraform-testing`.

## Goals / Non-Goals

**Goals:** Cockpit of one project/region with explicit retention, least-privilege tokens, the token secret in Secret Manager instead of the caller's hands, an optional alert manager, an empty second plan.

**Non-Goals (with evidence, provider v2.93.0, `/internal/services/cockpit`):**
- Grafana users: the service has no `grafana_user` resource (files: `source`, `token`, `alert_manager`, `exporter`, data sources, `token_ephemeral_resource`, two actions); only `scaleway_cockpit_grafana` (data source). The CLI has `scw cockpit grafana-user`, the provider does not. Not reachable without a CLI call, which the module must not make.
- Exporters (`scaleway_cockpit_exporter`): current, but the destination credentials are `datadog_destination.api_key` (sensitive, no write-only) and `otlp_destination.headers` (a plain `TypeMap`, **not** `Sensitive`, usually an auth header): third-party secrets in clear state. Left out of 1.0.0; can be added as a minor release once the provider marks them write-only.
- Deprecated resources `scaleway_cockpit` and `scaleway_cockpit_plan` (not in the v2.93.0 service files) and the argument `enable_managed_alerts` (`Deprecated`, "use preconfigured_alert_ids").
- Product (Scaleway-origin) data sources: created by Scaleway for every project; the module neither creates nor adopts them.
- Ephemeral `scaleway_cockpit_token` (`token_ephemeral_resource.go`): creates a token per run and deletes it on `Close`; not usable for a persistent agent token. Not used.

## Decisions

### Resources and arguments (provider `scaleway/scaleway`, floor `~> 2.93`)

The sparse provider checkout has one commit (tag v2.93.0, 2026-11-20), so per-argument introduction versions cannot be read from git history. The floor is therefore the version whose source was read and exercised by the real test, `~> 2.93`; the arguments below are all present in its schema.

| Resource | Arguments used | Notes (v2.93.0 source) |
|---|---|---|
| `scaleway_cockpit_source.this[key]` | `name` (ForceNew), `type` (ForceNew), `retention_days` (Required, 1..1825, in place), `project_id`, `region` | read-only: `id`, `url`, `push_url`, `origin`, `srn`, `synchronized_with_grafana`, `created_at`, `updated_at` |
| `scaleway_cockpit_token.this[key]` | `name` (ForceNew, Required), `scopes {query_metrics, write_metrics, setup_metrics_rules, query_logs, write_logs, setup_logs_rules, setup_alerts, query_traces, write_traces}` (ForceNew, MaxItems 1, Optional+Computed; every flag ForceNew), `project_id`, `region` | read-only: `id`, `secret_key` (Computed, Sensitive, **no write-only**), `created_at`, `updated_at`; no update function |
| `scaleway_cockpit_alert_manager.this` | `contact_points { email }` (list, in place), `preconfigured_alert_ids` (set, in place), `project_id`, `region` | read-only: `alert_manager_url`, `srn`; id `<region>/<project_id>/1`; delete disables the alert manager |
| `scaleway_secret.token[key]` | `name`, `path`, `tags`, `project_id`, `region` | one per token when `secret_manager.enabled` |
| `scaleway_secret_version.token[key]` | `secret_id`, `data_wo` (WriteOnly), `data_wo_version` (ForceNew) | `data`/`data_wo` are `ExactlyOneOf`; `data_wo` never in state |

Defaults that the module overrides (secure by default, sent explicitly): provider token scopes default to `write_metrics = true` and `write_logs = true` (`defaultCockpitTokenScopes`, applied when the block is absent or empty); the module sends all nine flags, default `false`, and requires at least one `true`, so an empty scope set never silently becomes a write token.

### Inputs (8)

- `project_id` (string, default `null` = provider project, UUID validation), `region` (string, default `null`, one of `fr-par`, `nl-ams`, `pl-waw`: the three regions answering `scw cockpit data-source list region=<r>` on 2026-11-28; `nl-ams`/`pl-waw` verified the same way), `name` (string, required, `^[a-z][a-z0-9-]{1,61}[a-z0-9]$`, prefix of every generated name), `tags` (list(string) `key=value`, default `[]`, Secret Manager secrets only).
- `data_sources` (map(object), default `{}`): key `^[a-z][a-z0-9-]{0,30}[a-z0-9]?$`; value `{ type = string (metrics|logs|traces), retention_days = number (integer 1..1825, required), name = optional(string, null) }`, final name `coalesce(name, "<name>-<key>")`.
- `tokens` (map(object), default `{}`): key as above; value `{ name = optional(string, null), scopes = object({ query_metrics, write_metrics, setup_metrics_rules, query_logs, write_logs, setup_logs_rules, setup_alerts, query_traces, write_traces — each optional(bool, false) }) }`; at least one scope `true` per token (validation). `scopes` is required: a token always states what it can do.
- `secret_manager` (object, default `{}`): `{ enabled = optional(bool, true), path = optional(string, "/") }`; `path` must start with `/`.
- `alert_manager` (object, default `null`): `{ contact_emails = optional(list(string), []), preconfigured_alert_ids = optional(set(string), []) }`; `null` = not created (the resource exists only when asked).

### Validations (each with a scenario)

`project_id` UUID; `region` enum; `name` pattern; `tags` `key=value`; `data_sources` key, `type`, `retention_days` integer within 1..1825 (the provider's own bound; per-type minimum/maximum are server-side, `data.scaleway_cockpit_config`, and surface as an API error at apply, documented in the README); `tokens` key, at-least-one scope; `secret_manager.path` starts with `/`; `alert_manager.contact_emails` match an e-mail pattern and are unique; `preconfigured_alert_ids` entries non-empty.

Preconditions: none needed beyond the variable validations; no cross-resource constraint exists (tokens are project-wide, not bound to a data source: Cockpit scopes are per data type).

### Checks (`checks.tf`, warnings)

- `token_scopes_mixed`: a token with a `query_*` scope **and** a `write_*` scope (agents should push, readers should query; mixing widens a leaked secret).
- `token_secret_exposed`: `secret_manager.enabled = false` while tokens exist (the key is then a sensitive output, and in state either way).
- `alert_manager_no_contact_point`: `alert_manager != null` with no `contact_emails` (alerts would fire to nobody).

### Secret handling

`scaleway_cockpit_token.secret_key` is `Computed` + `Sensitive` and has no write-only form (`grep WriteOnly internal/services/cockpit/*.go` returns nothing), so it **lands in state**. `DEVIATION(terraform-security)`: the secret key is stored in state (sensitive) because the provider offers no alternative; mitigations: (1) it is copied to Secret Manager so applications read it from there and no human or CI job needs the state; (2) the copy uses `data_wo` so the copy adds no second state entry; (3) `SECURITY.md` lists it in the what-lands-in-state table; (4) state must be encrypted with restricted access. The module cannot avoid the first entry: an ephemeral token (`scaleway_cockpit_token` ephemeral resource) is deleted when the run ends.

`scaleway_secret_version.token[key]`: `data_wo = scaleway_cockpit_token.this[key].secret_key`, `data_wo_version = parseint(substr(sha256(scaleway_cockpit_token.this[key].id), 0, 7), 16)`. A token is never updated in place, only replaced; a replacement changes its id, so the version number changes and the secret receives the new key (rotation follows the token). Seven hex digits stay below 2^28, a valid number for the `Int` argument. When `secret_manager.enabled = false`, the output `token_secret_keys` (sensitive) carries the keys: `DEVIATION(terraform-security)`, an explicit opt-out for callers that distribute keys themselves; the default output is `{}`.

`contact_emails` are personal data kept in state; documented in `SECURITY.md`.

### Replacement behaviour (data safety)

- Token: every argument and every scope flag is ForceNew, there is no update function: **any** change replaces the token and rotates the secret; consumers must read the secret again. Documented in the README and the `tokens` description.
- Data source: `name` and `type` are ForceNew, and a replacement drops the stored metrics/logs. Because the name derives from `var.name`, an innocent edit of `name` would destroy data. The module therefore sets `lifecycle { ignore_changes = [name] }` on the data sources: a renamed `name` has no effect on an existing source; to rename deliberately, use `-replace`. `type` stays a plain argument (changing it is a different data source, replacement is expected and visible in the plan). `retention_days` updates in place.
- Alert manager: one per project and region (id `<region>/<project>/1`). Create tolerates a pre-existing alert manager (HTTP 409 ignored), so applying the module over an already enabled alert manager adopts it, and **destroy disables it**, which removes its contact points. Documented: do not enable it from two configurations.

### Perpetual diff

`retention_days`, `name`, `type`, `project_id`, `region` are sent as the server reads them back. Tokens: the provider reads all nine scope flags back (`flattenCockpitTokenScopes`) and the module sends all nine, so the block never differs. `preconfigured_alert_ids`: Optional (not computed), read back filtered to the requested ids that are `enabled`/`enabling`, plus a `DiffSuppressFunc` ignoring order: no diff unless an id is rejected or still disabled, which the apply waits for. `contact_points` are a list read back in API order; the module sends them sorted (`sort()` of the unique emails) so the order is stable. The deprecated `enable_managed_alerts` is never set (it is Optional+Computed and not read back, so omitting it is diff-free). `scaleway_secret` `path` default is `/`, sent explicitly. Verified by the empty second plan of the real run.

### What lands in state

Data source attributes (ids, URLs, retention), token ids and scopes, **token `secret_key` (sensitive)**, `data_wo_version` (a number), secret ids/names/paths/tags, contact emails, preconfigured alert ids, alert manager URL and srn. The secret **value** of the Secret Manager copy is not in state (`data_wo`). The integration run greps a random sentinel through every artifact; since the key is generated by Scaleway, the run proves the converse for the copy: the secret value read back through `scw` equals the token that accepts a push, and the key appears in state only at `scaleway_cockpit_token.secret_key`.

### Outputs (6)

`project_id`, `region`, `data_sources` (`map({ id, name, type, retention_days, url, push_url })`; URLs are endpoints, not secrets), `tokens` (`map({ id, name, secret_id, secret_name })`, the Secret Manager reference or `null`), `token_secret_keys` (sensitive, `{}` unless `secret_manager.enabled = false`), `alert_manager_url` (`null` when not created). No input echo.

### Migration

First release: no state to migrate, no `moved` blocks.

### Testing and CI

Same as the family: unit suite in CI, fixture `tests/integration/` (`MODE=owner|least`, `least` SKIPPED without `*_LEAST` keys), `mise run test-integration`, job `test:integration:scaleway`, trivy scan, examples validated. No `DEVIATION(terraform-testing)`. Deviation list of this change: `DEVIATION(terraform-security)` x2 (token key in state; sensitive output on opt-out).

### Destructive edits (P6, documented in the input descriptions and the README)

- `alert_manager = null` (or destroying the module) deletes **every e-mail contact point of the project and region** (the provider lists and deletes them all, not only those the module created) and **disables alerting project-wide**. The module cannot guard this: a precondition cannot read prior state. It is spelled out in the `alert_manager` description and the README.
- Lowering `retention_days` drops the data older than the new retention irreversibly (the API applies it at once).
- `ignore_changes = [name]` ignores **any** later change of the source name, also an explicit `data_sources[k].name`: a deliberate rename needs `-replace`, which drops the stored data.
- Any token change replaces the token and invalidates the old secret key.

### Phase C plan, cost and the shared alert manager (P2, P3, P5)

Fr-par, prefix `tfmod-observability-it`, tag `purpose=module-test`: one custom metrics and one custom logs data source with the shortest accepted retention (the real minimum is read with `data.scaleway_cockpit_config` / `scw cockpit config`; the test uses the minimum), one push-only token (`write_logs`, `write_metrics`), one query token (`query_logs`), Secret Manager copies, an alert manager with one contact point `alerts@example.com` (reserved domain, null MX, RFC 7505: nobody is mailed; if the API refuses it, a `tfmod-it.leminnov.net` address is used only after checking that no A/AAAA/wildcard record exists for it), one preconfigured alert id from the data source if the API accepts it.

**Singleton preflight (B1, P3).** The alert manager and its contact points are shared by the whole project. `run.sh` calls `scw cockpit alert-manager get` and `scw cockpit contact-point list` before anything is created and ABORTS (touching nothing) unless the alert manager is disabled with zero contact points; it checks again right before `apply`; after `destroy` it asserts the project is back to disabled with zero contact points and FAILs otherwise (not only a listing). `examples/complete` is run under the same guard.

**Real-key needle (B2, P2).** The token key is server-generated, so no random sentinel is used. `run.sh` reads the push and query secrets from Secret Manager (`scw secret version access`) into 0600 files under `$work` (never a variable, never argv) and uses them as `grep -qF -f` needles, positive control first. Allowed locations: the state attribute `scaleway_cockpit_token.this[*].secret_key` (the documented deviation) and the plan's `prior_state` for it (plan JSON/plan members only through `prior_state`/`planned_values` of that attribute). The key must be absent from the logs, the outputs and every `scaleway_secret_version` attribute in state and plan. The checker removes the allowed attribute values from the parsed state/plan JSON and searches the remainder, and searches the logs, outputs and raw files minus the allowed state file.

Smoke: read the push token from Secret Manager, push one log line to the Loki push URL with `curl --config -` (secret via stdin, never argv), read it back with the query token (Loki query URL, retried: ingestion delay), check that the push token cannot query and the query token cannot push (401/403). Metrics ingestion needs Prometheus remote-write (snappy + protobuf), not cheap with curl: only the data source and its `push_url` are asserted. Then empty second plan, destroy, leftover listing (`scw cockpit data-source/token list`, `scw secret secret list`) filtered on this run's name. Cost: a log line and one Secret Manager secret are negligible, well under EUR 0.05, 5 to 10 minutes.
