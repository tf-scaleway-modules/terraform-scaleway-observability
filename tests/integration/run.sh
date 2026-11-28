#!/usr/bin/env bash
# Integration test of the module against a real Scaleway account (terraform-testing).
#
#   MODE=owner tests/integration/run.sh   owner keys (SCW_ACCESS_KEY, SCW_SECRET_KEY)
#   MODE=least tests/integration/run.sh   least-privilege keys; prints SKIPPED when
#                                         SCW_ACCESS_KEY_LEAST / SCW_SECRET_KEY_LEAST are unset
#
# Environment:
#   SCW_ACCESS_KEY, SCW_SECRET_KEY, SCW_DEFAULT_PROJECT_ID   credentials and project (read by tofu and scw)
#   RUN_SUFFIX   optional, default the epoch (the CI workflow passes the run ID)
#
# The alert manager and its contact points are shared by the whole project: the
# run ABORTS before creating anything unless the alert manager is disabled with
# zero contact points, checks again right before apply, and FAILS when the
# project is not back in that state after destroy (the module adopts an enabled
# alert manager and destroys every contact point of the project).
#
# Flow: preflight, plan, apply, server-side assertions with scw, smoke test (push
# one log line with the push token, query it back with the query token), secret
# checks with the REAL token keys as needles (read from Secret Manager into 0600
# files), empty second plan, destroy, singleton assertion, leftover listing.
# Everything is destroyed on exit, also on failure or interruption. The leftover
# check only lists, never deletes. No credential or key is ever printed or passed
# as an argument (curl reads its headers from stdin).
set -euo pipefail
set +x
umask 077

mode=${MODE:?set MODE to owner or least}
case $mode in
  owner) ;;
  least)
    if [ -z "${SCW_ACCESS_KEY_LEAST:-}" ] || [ -z "${SCW_SECRET_KEY_LEAST:-}" ]; then
      echo "integration[least]: SKIPPED, SCW_ACCESS_KEY_LEAST / SCW_SECRET_KEY_LEAST are not set (TESTING.md)"
      exit 0
    fi
    export SCW_ACCESS_KEY=$SCW_ACCESS_KEY_LEAST SCW_SECRET_KEY=$SCW_SECRET_KEY_LEAST
    ;;
  *)
    echo "integration[$mode]: FAIL: MODE must be owner or least" >&2
    exit 1
    ;;
esac
: "${SCW_ACCESS_KEY:?set SCW_ACCESS_KEY (see TESTING.md)}" "${SCW_SECRET_KEY:?set SCW_SECRET_KEY}" "${SCW_DEFAULT_PROJECT_ID:?set SCW_DEFAULT_PROJECT_ID}"
export SCW_DEFAULT_REGION=fr-par
region=$SCW_DEFAULT_REGION

suffix=$(printf '%s' "${RUN_SUFFIX:-$(date +%s)}" | tr -c 'a-zA-Z0-9-' '-')
suffix="${suffix%-}-$mode"
prefix=tfmod-observability-it-$suffix
marker=tfmod-it-$suffix

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
dir=$root/tests/integration
work=$(mktemp -d)
state=$work/terraform.tfstate
export TF_IN_AUTOMATION=1 TF_INPUT=0 TF_DATA_DIR=$work/.terraform TF_VAR_suffix=$suffix
needles=$work/needles # the real token keys, one per line, 0600

log() { echo "integration[$mode]: $*"; }
fail() {
  echo "integration[$mode]: FAIL: $*" >&2
  exit 1
}

# JSON helper: reads stdin, evaluates the python expression $1 on it as `d`.
jq_py() {
  local code=$1
  shift
  python3 -I -c 'import json, sys; d = json.load(sys.stdin); '"$code" "$@"
}

# ------------------------------------------------------------------------------
# Shared singleton: alert manager + contact points (P3)
# ------------------------------------------------------------------------------

# Prints the state of the alert manager of the project. Returns 0 only when it is
# disabled with zero contact points; 1 when it is not; 2 when it cannot be read.
singleton_state() {
  local am cp
  am=$(scw cockpit alert-manager get region="$region" -o json 2>&1) || {
    echo "alert-manager get failed"
    return 2
  }
  if ! printf '%s' "$am" | jq_py 'assert d.get("alert_manager_enabled") is False and not d.get("managed_alerts_enabled")' 2>/dev/null; then
    echo "alert manager is enabled"
    return 1
  fi
  # A disabled alert manager answers "cannot find resource 'alertmanager'".
  if cp=$(scw cockpit contact-point list region="$region" -o json 2>&1); then
    if ! printf '%s' "$cp" | jq_py '
items = d.get("contact_points", []) if isinstance(d, dict) else d
assert not items' 2>/dev/null; then
      echo "the project has contact points"
      return 1
    fi
  elif ! printf '%s' "$cp" | grep -q "cannot find resource 'alertmanager'"; then
    echo "contact-point list failed"
    return 2
  fi
  echo "alert manager disabled, no contact point"
  return 0
}

preflight() {
  local why rc=0
  why=$(singleton_state) || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "integration[$mode]: ABORT ($1): $why. The alert manager is shared by the project; nothing was created or changed (TESTING.md)." >&2
    exit 3
  fi
  log "preflight ($1): $why"
}

# ------------------------------------------------------------------------------
# Leftovers (lists only, never deletes)
# ------------------------------------------------------------------------------

# Prints "kind id name" for what exists under this run's prefix. Fails when a
# listing fails.
list_resources() {
  scw cockpit data-source list region="$region" -o json | jq_py '
for i in d:
    if i["name"].startswith(sys.argv[1]): print("data-source", i["id"], i["name"])' "$prefix" || return 1
  scw cockpit token list region="$region" -o json | jq_py '
for i in d:
    if i["name"].startswith(sys.argv[1]): print("token", i["id"], i["name"])' "$prefix" || return 1
  scw secret secret list region="$region" -o json | jq_py '
for i in d:
    if i["name"].startswith(sys.argv[1]): print("secret", i["id"], i["name"])' "$prefix" || return 1
}

list_leftovers() {
  echo "integration[$mode]: resources named $prefix:" >&2
  list_resources >&2 || echo "integration[$mode]: listing failed" >&2
}

# Prints the last lines of the log $1 without any line holding a token key.
print_log_filtered() {
  if [ -s "$needles" ]; then
    { grep -avF -f "$needles" "$1" || true; } | tail -20 >&2
  else
    echo "integration[$mode]: log withheld (token keys not loaded yet)" >&2
  fi
}

# Deletes everything in $work except the state (and the plugin directory a rerun of
# the destroy needs): needles, key files, plan files and logs are secrets.
purge_work_except_state() {
  find "$work" -mindepth 1 -maxdepth 1 ! -name 'terraform.tfstate*' ! -name .terraform -exec rm -rf {} +
}

destroyed=false
cleanup() {
  local rc=$? why sr=0
  trap - EXIT INT TERM
  if ! $destroyed && [ -f "$state" ]; then
    log "destroying"
    if ! tofu -chdir="$dir" destroy -auto-approve -no-color >"$work/destroy.txt" 2>&1; then
      print_log_filtered "$work/destroy.txt"
      purge_work_except_state
      # Keep the state: it lists what is left, and a later destroy can use it.
      echo "integration[$mode]: destroy failed; state kept in $work (TF_DATA_DIR=$work/.terraform): rerun the destroy from it, or delete the resources named $prefix by hand. The project alert manager may still be enabled with contact points (scw cockpit alert-manager get / contact-point list)" >&2
      list_leftovers
      exit 1
    fi
    destroyed=true
    # After a failed run the project singleton must be pristine again.
    why=$(singleton_state) || sr=$?
    if [ "$sr" -ne 0 ]; then
      echo "integration[$mode]: FAIL: after the failed run the project alert manager is not pristine: $why" >&2
      [ "$rc" -ne 0 ] || rc=1
    fi
  fi
  # Passing (rc 0) with the work directory removed: the state file only lives there.
  rm -rf "$work"
  exit "$rc"
}
# An interrupted run exits with the signal status after the cleanup (never PASS).
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# ------------------------------------------------------------------------------
# Real-key needle (P2)
# ------------------------------------------------------------------------------

# Reads the token keys from Secret Manager into $needles (0600, one per line).
load_needles() {
  local ids id n
  ids=$(tofu -chdir="$dir" output -json tokens | jq_py '
for k in sorted(d): print(d[k]["secret_id"].split("/")[-1])')
  : >"$needles"
  n=0
  for id in $ids; do
    # The payload goes from scw straight into a file; newlines are stripped so no
    # empty pattern can match everything.
    scw secret version access "$id" revision=1 region="$region" raw=true | tr -d '\n\r' >"$work/key.$n"
    [ "$(wc -c <"$work/key.$n")" -ge 20 ] || fail "token key $n read from Secret Manager is too short"
    cat "$work/key.$n" >>"$needles"
    echo >>"$needles"
    rm -f "$work/key.$n"
    n=$((n + 1))
  done
  [ "$n" -eq 2 ] || fail "expected 2 token secrets, got $n"
}

contains_needle() { grep -aqF -f "$needles" "$1"; }
occurrences() { grep -aoF -f "$needles" "$1" | wc -l; }
assert_no_key() {
  if contains_needle "$1"; then
    fail "a token key appears in $2"
  fi
}

# Positive control: the search must be able to fail.
self_test() {
  printf 'noise %s noise' "$(head -n1 "$needles")" >"$work/selftest.txt"
  contains_needle "$work/selftest.txt" || fail "self-test: the key search does not detect a planted key"
  rm -f "$work/selftest.txt"
  log "self-test: the key search detects a planted key"
}

# Allowed location: scaleway_cockpit_token.secret_key in the state, and in the
# prior state of a plan. Every other place must be clean.
secret_checks() {
  local f allowed
  self_test
  tofu -chdir="$dir" state pull >"$work/state.pulled"
  tofu -chdir="$dir" show -no-color -json >"$work/state.json"
  tofu -chdir="$dir" output -json >"$work/outputs.json"
  # Positive control on the real data: the keys ARE in the state at the allowed place.
  contains_needle "$work/state.pulled" || fail "the token keys are not in the state: the control is broken"
  for f in state.pulled state.json plan2.json; do
    allowed=$(python3 -I "$dir/strip_allowed.py" "$work/$f" "$work/$f.stripped")
    [ "$allowed" -ge 2 ] || fail "$f: expected the two token keys at the allowed location, found $allowed"
    assert_no_key "$work/$f.stripped" "$f outside scaleway_cockpit_token.secret_key (e.g. a scaleway_secret_version attribute)"
  done
  # tofu plan members: tfstate* are JSON states, tfplan is a binary that embeds the
  # prior and the planned state (the allowed attribute, at most twice per token).
  python3 -I -c '
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    z.extractall(sys.argv[2])' "$work/plan2.bin" "$work/plan2.members"
  for f in tfstate tfstate-prev; do
    [ -f "$work/plan2.members/$f" ] || continue
    python3 -I "$dir/strip_allowed.py" "$work/plan2.members/$f" "$work/plan2.members/$f.stripped" >/dev/null
    assert_no_key "$work/plan2.members/$f.stripped" "the plan member $f outside the allowed attribute"
  done
  while IFS= read -r f; do
    case $f in */tfstate | */tfstate-prev | */tfplan) continue ;; esac
    assert_no_key "$f" "the plan member ${f#"$work/plan2.members/"}"
  done < <(find "$work/plan2.members" -type f ! -name '*.stripped')
  if [ -f "$work/plan2.members/tfplan" ] && [ "$(occurrences "$work/plan2.members/tfplan")" -gt 4 ]; then
    fail "tfplan holds more than the prior and planned copy of each token secret_key (a write-only value leaked into the plan?)"
  fi
  # Logs, outputs, and the saved plan JSON are checked above; the rest here.
  assert_no_key "$work/outputs.json" "the outputs"
  assert_no_key "$work/plan.txt" "the plan output"
  assert_no_key "$work/apply.txt" "the apply log"
  assert_no_key "$work/plan2.txt" "the second plan output"
  # Secret Manager copy: no scaleway_secret_version attribute in state or plan holds a key (stripped files above);
  # and the copy must be the key that works (smoke test).
  log "the token keys are only in the state at scaleway_cockpit_token.secret_key (allowed, DEVIATION) and the prior state of the plan; absent from logs, outputs, secret versions"
}

# ------------------------------------------------------------------------------
# Server-side assertions and smoke test
# ------------------------------------------------------------------------------

check_server() {
  scw cockpit data-source list region="$region" -o json >"$work/sources.json"
  python3 -I -c '
import json, sys
d = json.load(open(sys.argv[1])); p = sys.argv[2]
mine = {i["name"]: i for i in d if i["name"].startswith(p)}
assert set(mine) == {p + "-logs", p + "-metrics"}, "data sources %s" % sorted(mine)
for i in mine.values():
    assert i["retention_days"] == 1, "retention %s" % i["retention_days"]
    assert i["origin"] == "custom", "origin %s" % i["origin"]
assert mine[p + "-logs"]["type"] == "logs" and mine[p + "-metrics"]["type"] == "metrics", "types"' "$work/sources.json" "$prefix" ||
    fail "data source assertions"
  scw cockpit token list region="$region" -o json >"$work/tokens.json"
  python3 -I -c '
import json, sys
d = json.load(open(sys.argv[1])); p = sys.argv[2]
mine = {i["name"]: i for i in d if i["name"].startswith(p)}
assert set(mine) == {p + "-agent", p + "-reader"}, "tokens %s" % sorted(mine)
assert len(mine[p + "-agent"]["scopes"]) == 2, "agent scopes %s" % mine[p + "-agent"]["scopes"]
assert len(mine[p + "-reader"]["scopes"]) == 1, "reader scopes %s" % mine[p + "-reader"]["scopes"]
assert not any("secret_key" in i and i["secret_key"] for i in mine.values()), "list returns a key"' "$work/tokens.json" "$prefix" ||
    fail "token assertions"
  scw secret secret list region="$region" -o json | jq_py '
mine = [i for i in d if i["name"].startswith(sys.argv[1])]
assert len(mine) == 2, "secrets %d" % len(mine)
assert all(i["path"] == "/tfmod-observability-it" for i in mine), "path"
assert all(i["version_count"] == 1 for i in mine), "versions"' "$prefix" || fail "secret assertions"
  scw cockpit alert-manager get region="$region" -o json | jq_py '
assert d["alert_manager_enabled"] is True, "alert manager not enabled"' || fail "alert manager not enabled"
  scw cockpit contact-point list region="$region" -o json | jq_py '
items = d.get("contact_points", []) if isinstance(d, dict) else d
mails = sorted(i["email"]["to"] if isinstance(i.get("email"), dict) else i.get("email") for i in items)
assert mails == ["alerts@example.com"], mails' || fail "contact point assertions"
  tofu -chdir="$dir" output -json | jq_py '
assert d["alert_manager_url"]["value"], "alert manager url"
assert all(t["secret_id"] and t["secret_name"] for t in d["tokens"]["value"].values()), "secret references"
assert d["data_sources"]["value"]["logs"]["push_url"].endswith("/loki/api/v1/push"), "push url"' || fail "outputs"
  log "server: 2 custom sources (1 day), 2 tokens (2 and 1 scopes), 2 secrets, alert manager with one contact point"
}

# curl with the token as a header read from stdin: never in argv, never printed.
# $1 key file, rest: curl arguments. Prints the HTTP status only.
curl_token() {
  local keyfile=$1
  shift
  printf 'header = "X-Token: %s"\n' "$(cat "$keyfile")" | curl -sS -o "$work/curl.out" -w '%{http_code}' --config - "$@"
}

smoke() {
  local logs agent reader code found=false ts
  logs=$(tofu -chdir="$dir" output -json data_sources | jq_py 'print(d["logs"]["url"])')
  # needles holds the two keys in secret-id order; map them to agent/reader by the tokens output.
  agent=$work/agent.key
  reader=$work/reader.key
  for k in agent reader; do
    scw secret version access "$(tofu -chdir="$dir" output -json tokens | jq_py 'print(d[sys.argv[1]]["secret_id"].split("/")[-1])' "$k")" revision=1 region="$region" raw=true | tr -d '\n\r' >"$work/$k.key"
  done
  ts=$(date +%s)000000000
  code=$(curl_token "$agent" -H 'Content-Type: application/json' \
    --data "{\"streams\":[{\"stream\":{\"job\":\"tfmod-it\"},\"values\":[[\"$ts\",\"$marker\"]]}]}" "$logs/loki/api/v1/push") ||
    fail "smoke: push request failed"
  [ "$code" = 204 ] || fail "smoke: push with the push token answered HTTP $code"
  log "smoke: log line pushed with the push token (HTTP 204)"
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    code=$(curl_token "$reader" -G --data-urlencode "query={job=\"tfmod-it\"} |= \"$marker\"" \
      --data-urlencode "start=$(($(date +%s) - 900))000000000" "$logs/loki/api/v1/query_range") || code=000
    if [ "$code" = 200 ] && grep -qF "$marker" "$work/curl.out"; then
      found=true
      break
    fi
    sleep 5
  done
  $found || fail "smoke: the pushed line was not returned by the query token (last HTTP $code)"
  log "smoke: line read back with the query token"
  code=$(curl_token "$reader" -H 'Content-Type: application/json' --data "{\"streams\":[{\"stream\":{\"job\":\"tfmod-it\"},\"values\":[[\"$ts\",\"x\"]]}]}" "$logs/loki/api/v1/push") || code=000
  case $code in 401 | 403) ;; *) fail "smoke: the query token could push (HTTP $code)" ;; esac
  code=$(curl_token "$agent" -G --data-urlencode 'query={job="tfmod-it"}' "$logs/loki/api/v1/query_range") || code=000
  case $code in 401 | 403) ;; *) fail "smoke: the push token could query (HTTP $code)" ;; esac
  log "smoke: query token cannot push, push token cannot query (HTTP $code)"
  rm -f "$agent" "$reader" "$work/curl.out"
}

second_plan_empty() {
  local rc=0
  tofu -chdir="$dir" plan -no-color -detailed-exitcode -out="$work/plan2.bin" >"$work/plan2.txt" 2>&1 || rc=$?
  if [ "$rc" -ne 0 ]; then
    sed -n '/will be\|must be\|forces replacement/,+12p' "$work/plan2.txt" | grep -vF -f "$needles" >&2 || true
    fail "second plan is not empty (exit $rc)"
  fi
  tofu -chdir="$dir" show -no-color -json "$work/plan2.bin" >"$work/plan2.json"
  log "second plan empty (exit 0)"
}

# ------------------------------------------------------------------------------
# Run
# ------------------------------------------------------------------------------

preflight "before plan"
tofu -chdir="$dir" init -no-color -backend-config="path=$state" >/dev/null
tofu -chdir="$dir" plan -no-color -out="$work/plan.bin" >"$work/plan.txt"
log "planned"
preflight "right before apply"
start=$(date +%s)
tofu -chdir="$dir" apply -no-color -auto-approve "$work/plan.bin" >"$work/apply.txt" 2>&1 || {
  tail -20 "$work/apply.txt" >&2
  fail "apply"
}
log "applied in $(($(date +%s) - start))s"

load_needles
check_server
smoke
second_plan_empty
secret_checks

tofu -chdir="$dir" destroy -auto-approve -no-color >"$work/destroy.txt" 2>&1 || {
  print_log_filtered "$work/destroy.txt"
  fail "destroy"
}
destroyed=true
assert_no_key "$work/destroy.txt" "the destroy log"
log "destroyed"
why=$(singleton_state) || fail "after destroy the project alert manager is not back to disabled with zero contact points: $why"
log "after destroy: $why"
left=$(list_resources | wc -l) || {
  echo "integration[$mode]: listing failed" >&2
  fail "leftover listing failed"
}
if [ "$left" -ne 0 ]; then
  list_leftovers
  fail "$left resource(s) left over after destroy"
fi
log "no leftover named $prefix"
log "PASS"
