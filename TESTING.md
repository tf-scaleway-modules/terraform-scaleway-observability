# Testing

Two suites: unit tests that never contact Scaleway, and an integration fixture that applies the module to a real account. Run the cheap checks first.

## Format, lint, validate, scan

```sh
tofu fmt -check -recursive
tflint --init && tflint --recursive
tofu init -backend=false && tofu validate
for d in examples/*/ tests/integration/; do (cd "$d" && tofu init -backend=false && tofu validate); done
mise run scan     # trivy config and trivy fs, as the Trivy CI job
```

`pre-commit run -a` runs the formatting and lint hooks and regenerates the terraform-docs block of the README.

## Unit tests

```sh
mise run test     # tofu test
```

`tests/main.tftest.hcl` uses `mock_provider "scaleway"`: no account, no key, no network beyond `tofu init`. It covers the
arguments sent to sources, tokens (all nine scope flags), secrets and the alert manager, one rejected-input run per
validation, one run per `check` in `checks.tf` (and a silent configuration), and the outputs. CI runs it in
the `validate-opentofu` job (GitHub Actions).

## Integration tests

`tests/integration/` applies the module to a real Scaleway account (region `fr-par`). It is run by
`mise run test-integration` and by the `integration` GitHub workflow, never by the unit suite. `run.sh` modes:

**Shared singleton guard.** The alert manager and its contact points belong to the whole project. `run.sh` aborts (exit 3, nothing created) unless `scw cockpit alert-manager get` says disabled and `scw cockpit contact-point list` is empty, checks again right before `apply`, and FAILS if the project is not back to that state after `destroy` (the module adopts an enabled alert manager and destroy deletes every contact point of the project). The contact point is `alerts@example.com` (reserved, null MX): nobody is mailed.

| Mode | Keys | What it proves |
|------|------|----------------|
| `owner` | `SCW_ACCESS_KEY`, `SCW_SECRET_KEY`, `SCW_DEFAULT_PROJECT_ID` | Plan and apply of a custom metrics and a custom logs data source (short retention), a push-only and a query token, their Secret Manager copies and the alert manager with one contact point; server-side assertions with `scw`; smoke test (push one log line with the push token read from Secret Manager, query it back with the query token, cross 401/403); the REAL token keys (read from Secret Manager into 0600 files) as needles over plan JSON, every member of the second plan file, `tofu state pull`, outputs and logs, allowed only at `scaleway_cockpit_token.secret_key` of the state and the prior state of the plan; empty second plan; destroy; no leftover |
| `least` | `SCW_ACCESS_KEY_LEAST`, `SCW_SECRET_KEY_LEAST`; prints `SKIPPED` when unset | The same flow with the least-privilege keys of `SECURITY.md` |

Names carry the prefix `tfmod-observability-it-<suffix>` (GitHub run ID or epoch) and the tag `purpose=module-test`. The run
destroys what it created on exit, also on failure or interruption (`EXIT`, `INT`, `TERM`). The leftover check only lists
resources by this run's name and never deletes. Secrets reach `curl` through `--config -` on stdin, never argv.

`examples/complete` is the broad scenario (three data source types, two tokens, alert manager). Apply it only when `scw cockpit alert-manager get` says disabled and `scw cockpit contact-point list` is empty (the same guard as `run.sh`), then check the project is back to that state after destroy: `tofu apply`,
`tofu plan -detailed-exitcode` must exit 0, `tofu destroy`.

### Known limitations

- Metrics ingestion needs Prometheus remote-write (snappy + protobuf), not exercised: only the metrics data source and its
  `push_url` are asserted. Logs are pushed and queried.
- Retention bounds are server-side (`scaleway_cockpit_config`: 1 to 1825 days for custom metrics, logs and traces in fr-par on 2026-11-28); the fixture uses 1 day.
- The binary `tfplan` member of a plan file embeds the prior and the planned state and cannot be parsed: the run bounds the occurrences of the keys there to two per token (the allowed attribute) instead of locating them.
- The Cockpit project sandbox already has Scaleway product data sources and possibly an alert manager: the run touches only
  resources it names, and the alert manager of the sandbox project must be disabled before the run (the module adopts an existing one and destroy disables it).
- A saved plan file may carry write-only values in provider-private data: treat it as a secret, never persist or upload it.

### Cost and duration

Well under EUR 0.05 and 5 to 10 minutes: one log line, one Secret Manager secret pro rata, free-tier-sized retention.

### Running in CI

The workflow `.github/workflows/integration.yml` needs `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` and `SCW_DEFAULT_PROJECT_ID` (optionally `SCW_ACCESS_KEY_LEAST`, `SCW_SECRET_KEY_LEAST`) as **secrets of the GitHub environment `scaleway-sandbox`**, created by a maintainer. The environment is restricted to the `main` branch and `v*` tags, so a pull request or any other ref never receives the keys, and only the integration job declares it. The workflow never runs on pull requests. Without the secrets it shows the test job as skipped, with a `SKIPPED` warning. It runs on release tags, on pushes to `main` that change `*.tf` or `tests/**`, weekly and on manual dispatch, one run at a time (`concurrency: scaleway-sandbox`), with `tofu` and `scw` downloaded and checksum-verified.

### Running locally

```sh
SCW_DEFAULT_PROJECT_ID=<project id> SCW_ACCESS_KEY=<key> SCW_SECRET_KEY=<secret> mise run test-integration
```

`MODE=owner tests/integration/run.sh` runs one mode.
