## 1. Module code

- [x] 1.1 `versions.tf`: `required_version = ">= 1.11.0"`, provider `scaleway/scaleway` `~> 2.93`, no `provider`/`backend` block
- [x] 1.2 `variables.tf`: the 8 inputs of `module-contract`, grouped by theme, every `description` and `type`, every validation with the messages of the specs
- [x] 1.3 `main.tf`: `scaleway_cockpit_source.this` (for_each, `ignore_changes = [name]`), `scaleway_cockpit_token.this` (all nine scope flags sent), `scaleway_secret.token` + `scaleway_secret_version.token` (`data_wo`, `data_wo_version`), `scaleway_cockpit_alert_manager.this` (for_each over a one-key map, sorted contact points)
- [x] 1.4 `checks.tf`: `token_scopes_mixed`, `token_secret_exposed`, `alert_manager_no_contact_point`
- [x] 1.5 `outputs.tf`: the 6 outputs (`token_secret_keys` sensitive, `{}` by default)
- [x] 1.6 `# DEVIATION(terraform-security)` comments on the token `secret_key` (state) and on `token_secret_keys`

## 2. Unit tests (`tests/main.tftest.hcl`, mock provider)

- [x] 2.1 Happy paths: sources of the three types, push-only token (nine flags sent), query token, Secret Manager copy (`data_wo_version` set), opt-out, alert manager with and without contact points, region/project passthrough, tags on secrets
- [x] 2.2 One `expect_failures` run per validation: project_id, region, name, tags, data source key/type/retention (0, 2000, 7.5), token key, no scope, secret path, contact email invalid and duplicate, empty rule id
- [x] 2.3 One run per check (`token_scopes_mixed`, `token_secret_exposed`, `alert_manager_no_contact_point`) asserting the warning, and one run where each stays silent (`command = plan` where values are known)
- [x] 2.4 Output runs: `data_sources`, `tokens` reference without key, `token_secret_keys` `{}` by default and filled on opt-out, `alert_manager_url`

## 3. Examples

- [x] 3.1 `examples/minimal`: `versions.tf`, `providers.tf`, `main.tf`, `outputs.tf`; one logs data source and one push-only token copied to Secret Manager
- [x] 3.2 `examples/complete`: metrics, logs and traces sources, a push-only and a query token, alert manager with a contact point (variable, no default address) and preconfigured rule ids, tags including `purpose=module-test`, names prefixed `tfmod-observability-it`

## 3b. Integration fixture and CI

- [x] 3b.1 `tests/integration/` (`main.tf` with variables, `versions.tf` empty `backend "local"`, `providers.tf`, `outputs.tf`): `source = "../.."`, names `tfmod-observability-it-<suffix>`, metrics + logs sources with the minimum accepted retention, push-only token, query token, alert manager with one contact point `alerts@example.com` (reserved, null MX)
- [x] 3b.2 `tests/integration/run.sh` like `scaleway-redis`: `MODE=owner|least` (SKIPPED when `SCW_ACCESS_KEY_LEAST` unset), `set -euo pipefail; set +x`, traps `EXIT`, `INT` (130), `TERM` (143), unique suffix, plan -> apply -> `scw cockpit data-source/token list` and `scw secret` assertions -> smoke (secret read with `scw secret version access`, `curl --config -` via stdin: push one log line, query it back with the query token, 401/403 crosschecks) -> real-key needle (B2): read each token secret from Secret Manager into a 0600 file under the work dir, positive control first, `grep -qF -f`, searched in the plan JSON, every member of the unzipped plan file, `tofu state pull`, outputs and logs, allowed only at `scaleway_cockpit_token.secret_key` of the state and the prior_state of the plan, absent from every `scaleway_secret_version` attribute -> `plan -detailed-exitcode` == 0 -> destroy (captured, printed filtered on failure; on failed destroy delete everything in the work dir except the state) -> leftover listing filtered on this run's name (LIST only; "listing failed" when `scw` fails). Credentials never in argv or logs; plan files are secrets
- [x] 3b.2b Singleton preflight (B1, P3): `scw cockpit alert-manager get` + `scw cockpit contact-point list`; ABORT before any create unless the alert manager is disabled with zero contact points; re-check right before apply; after destroy assert disabled + zero contact points, FAIL otherwise; the same guard before the `examples/complete` apply
- [x] 3b.3 `mise.toml` task names unchanged (`test`, `scan`, `test-integration`, `spec-validate`...); `.github/workflows/integration.yml` as the canonical one with the repository guard and a module-specific `timeout-minutes` (20)
- [x] 3b.4 `TESTING.md` (suites, costs, known limitations: metrics push not exercised, custom retention minimum is server-side) and `SECURITY.md` (what lands in state with the token key, deviations, exact least-privilege permission sets verified with `scw iam permission-set list`, CI variables protected + masked + scoped to `scaleway-sandbox`, no invented mailbox)

## 4. Documentation

- [x] 4.1 `README.md` like `scaleway-redis`: exact logo/badge header, usage with `?ref=v1.0.0` (GitHub only), features, replacement/rotation section (tokens, data sources, alert manager singleton), what lands in state, compatibility table, `BEGIN_TF_DOCS`/`END_TF_DOCS` block, exact License/Disclaimer ending and link definitions
- [x] 4.1b README and input descriptions state the destructive edits (P6): `alert_manager = null` or destroy deletes every e-mail contact point of the project and disables alerting project-wide; lowering `retention_days` drops older data irreversibly; `ignore_changes = [name]` ignores a later explicit `name` too; any token change invalidates the old key
- [x] 4.2 README compatibility table "not yet applied" until Phase C fills it

## 5. Validation (no task is done while these fail)

- [x] 5.1 `tofu fmt -check -recursive`
- [x] 5.2 `tofu` and `terraform` `init -backend=false && validate` in root, each example and `tests/integration`
- [x] 5.3 `tflint --init && tflint --recursive`
- [x] 5.4 `tofu test`; `mise run scan`; `bash -n` and `shellcheck` on `tests/integration/run.sh`
- [x] 5.5 `pre-commit run -a` twice (`git add -N .` first, `git reset -q` after)
- [x] 5.6 `mise run spec-validate`
- [x] 5.7 Kit files byte-identical to `../scaleway-redis` (`cmp`), `mise.local.toml` gitignored (`git check-ignore`)

## 6. Real-account tests (Phase C, only when the user approves; fr-par, local state)

Estimated cost well under EUR 0.05 and 5 to 10 minutes: Cockpit custom sources bill per ingested volume (one log line), one Secret Manager secret pro rata; no per-resource fee is known for the alert manager (verified on the invoice view after the run).

- [x] 6.0 Preflight passes (alert manager disabled, zero contact points)
- [x] 6.1 `mise run test-integration` (owner): apply, server-side assertions, smoke (push one log line with the push token, query it back with the query token, cross 401/403), real-key needle, empty second plan, destroy, project singleton back to disabled/zero contact points, no leftover
- [x] 6.2 `examples/complete`: apply, `plan -detailed-exitcode` exits 0, destroy always
- [x] 6.3 `scw cockpit data-source list`, `scw cockpit token list`, `scw secret secret list` show no `tfmod-observability-it` leftover and the alert manager of the sandbox project is disabled again with zero contact points (FAIL otherwise)
- [x] 6.4 Fill the README compatibility table (provider 2.93.0, OpenTofu 1.13.10, date, what was applied)

## 7. Release

- [x] 7.1 Commit subject (reads as the CHANGELOG line): "Create Scaleway Cockpit data sources, least-privilege tokens with Secret Manager copies and an optional alert manager"; no CHANGELOG.md edit (git-cliff at release); first tag `v1.0.0`; archive the change (fix TBD Purpose)
