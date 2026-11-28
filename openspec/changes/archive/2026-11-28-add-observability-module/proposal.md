## Why

Scaleway Cockpit is configured by hand or with raw provider resources that ship the provider's permissive defaults: a token without scopes silently gets `write_metrics` and `write_logs`, the token secret key sits in state, and the alert manager is enabled without any contact point. Teams need one reviewed, secure-by-default module for the Cockpit of a project, next to the other `scaleway-*` modules.

## What Changes

First release, semver **major 1.0.0** (initial release, `terraform-versioning`); nothing existing changes.

- `scaleway_cockpit_source` per entry of `data_sources` (type `metrics`, `logs` or `traces`, explicit `retention_days`); URLs and push URLs are outputs.
- `scaleway_cockpit_token` per entry of `tokens`; the nine scopes are all `false` unless set and at least one must be `true` (least privilege; push-only tokens for agents are the documented pattern). A scope change replaces the token (every token argument is ForceNew) and rotates its secret.
- Secret Manager copy of each token secret key (`scaleway_secret` + `scaleway_secret_version` with write-only `data_wo`), on by default; the outputs expose the secret reference, never the key. `secret_manager.enabled = false` is an explicit opt-out that exposes a sensitive `token_secret_keys` output.
- Optional `scaleway_cockpit_alert_manager.this` (`alert_manager = null` by default): `contact_emails` and `preconfigured_alert_ids`. Warning check when it is enabled without a contact point.
- Inputs: `project_id`, `region` (`fr-par`, `nl-ams`, `pl-waw`), `name`, `data_sources`, `tokens`, `secret_manager`, `alert_manager`, `tags`. Outputs: `project_id`, `region`, `data_sources`, `tokens`, `token_secret_keys`, `alert_manager_url`.
- Out of scope, with schema evidence in the design: Grafana users (no resource in provider v2.93.0), exporters (third-party credentials in plain state), the deprecated `scaleway_cockpit` / `scaleway_cockpit_plan` and the deprecated `enable_managed_alerts`.
- Testing: unit suite (`tofu test`, mock provider); real fixture `tests/integration/` with `run.sh` (owner and least-privilege modes), `mise run test-integration`, CI job, `TESTING.md`; examples with a `providers.tf`; README compatibility table filled after the real-account runs.
- Repository kit copied from `scaleway-redis` (CI, pre-commit, mise, skills, `.cliff.toml`); `AGENTS.md`, `SECURITY.md`, `TESTING.md`, `openspec/config.yaml` rewritten for this module.
- State: data source attributes, token ids and scopes, **the token `secret_key` (sensitive, no write-only form: DEVIATION(terraform-security))**, contact emails, alert manager URL, `data_wo_version` numbers (see design).

## Capabilities

### New Capabilities

- `module-contract`: tool and provider floors, no provider/backend block, input and output contract, defaults, project/region/name/tags validation, Secret Manager settings, outputs, secret exposure rules.
- `data-sources`: custom metrics, logs and traces data sources, type and retention validation, URLs, replacement behaviour of `name` and `type`.
- `access`: tokens, least-privilege scopes, replacement and rotation, Secret Manager copy, the opt-out output, mixed-scope warning.
- `alerting`: the optional alert manager, contact points, preconfigured alert rules, the no-contact-point warning.

### Modified Capabilities

None.

## Impact

- New HCL in the repo root (`versions.tf`, `variables.tf`, `main.tf`, `outputs.tf`, `checks.tf`), `tests/main.tftest.hcl`, `examples/minimal`, `examples/complete`, `tests/integration/`, README.
- Depends on provider `scaleway/scaleway ~> 2.93` and OpenTofu/Terraform >= 1.11.0.
- A real-account test (Phase C, fr-par) creates and destroys Cockpit resources and a Secret Manager secret; cost is negligible (design, tasks 6).
- Standards applied: `quality-simplicity`, `quality-efficiency`, `quality-security`, `quality-production-readiness`, `terraform-providers`, `terraform-security`, `terraform-variables`, `terraform-outputs`, `terraform-versioning`, `terraform-testing`.
