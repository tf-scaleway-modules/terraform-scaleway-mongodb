#!/usr/bin/env bash
# Integration test of the module against a real Scaleway project (terraform-testing).
#
#   MODE=owner tests/integration/run.sh   full run with the owner keys
#   MODE=least tests/integration/run.sh   same run with the least-privilege keys; prints SKIPPED when
#                                         SCW_ACCESS_KEY_LEAST / SCW_SECRET_KEY_LEAST are unset
#
# Environment (never printed, never passed as an argument):
#   SCW_ACCESS_KEY, SCW_SECRET_KEY, SCW_DEFAULT_PROJECT_ID   credentials of the mode, read by tofu and scw
#   RUN_SUFFIX   optional, default CI_PIPELINE_ID or the epoch
#
# One run, region fr-par, smallest sizes: plan (the random passwords must appear
# nowhere in the plan JSON or the plan file), apply, server-side assertions with
# the scw CLI, TLS handshake and (when mongosh is installed) a ping and a write
# through ping.js, an empty second plan, the STILL PUBLIC warning, then the
# restore step: a second instance created from the manual snapshot, its
# assertions and an empty plan. Everything is destroyed on exit, also on
# failure or interruption, and the resources still carrying the run prefix are
# only listed, never deleted by prefix. The state stays outside the repository.
set -euo pipefail
set +x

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
region=fr-par

suffix=$(printf '%s' "${RUN_SUFFIX:-${CI_PIPELINE_ID:-$(date +%s)}}" | tr -c 'a-zA-Z0-9' '-')
suffix="${suffix%-}"
prefix="tfmod-mongodb-it-$suffix"

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
fixture=$root/tests/integration
work=$(mktemp -d)
chmod 700 "$work"
export TF_IN_AUTOMATION=1 TF_INPUT=0 TF_DATA_DIR=$work/.terraform
state=$work/terraform.tfstate

# Random test passwords (24+ characters, the four character classes), held in
# the environment of this process only; the files below are 0600 in $work.
random_password() { printf 'Aa1!%s' "$(openssl rand -hex 14)"; }
admin_password=$(random_password)
app_password=$(random_password)
export TF_VAR_prefix=$prefix TF_VAR_admin_password=$admin_password TF_VAR_app_password=$app_password
TF_VAR_snapshot_expires_at=$(date -u -d '+1 day' +%Y-%m-%dT%H:%M:%SZ)
export TF_VAR_snapshot_expires_at
umask 077
printf '%s\n%s\n' "$admin_password" "$app_password" >"$work/secrets"

log() { echo "integration[$mode]: $*"; }
fail() {
  echo "integration[$mode]: FAIL: $*" >&2
  exit 1
}

tf() { tofu -chdir="$fixture" "$@"; }

# Prints what exists under this run's prefix (lists only, never deletes). Returns
# non-zero, after saying "listing failed", when a scw call fails: an empty
# listing must then not be read as "nothing left".
list_leftovers() {
  local out
  out=$(scw mongodb instance list region=$region -o json 2>/dev/null) || { echo "integration[$mode]: listing failed (mongodb instances)" >&2; return 1; }
  printf '%s' "$out" | jq -r --arg p "$prefix" '.[] | select(.name | startswith($p)) | "mongodb instance \(.name) \(.id)"'
  out=$(scw mongodb snapshot list region=$region -o json 2>/dev/null) || { echo "integration[$mode]: listing failed (mongodb snapshots)" >&2; return 1; }
  printf '%s' "$out" | jq -r --arg p "$prefix" '.[] | select((.instance_name // "") | startswith($p)) | "mongodb snapshot \(.name) \(.id)"'
  out=$(scw vpc private-network list region=$region -o json 2>/dev/null) || { echo "integration[$mode]: listing failed (private networks)" >&2; return 1; }
  printf '%s' "$out" | jq -r --arg p "$prefix" '.[] | select(.name | startswith($p)) | "private network \(.name) \(.id)"'
}

destroyed=false
cleanup() {
  local rc=$?
  trap - EXIT INT TERM
  if ! $destroyed && [ -f "$state" ]; then
    log "destroying"
    if ! tf destroy -auto-approve -no-color >"$work/destroy.txt" 2>&1; then
      grep -vF -f "$work/secrets" "$work/destroy.txt" | tail -20 >&2 || true
      # Keep only the state: it lists what is left, and a later destroy can use it.
      rm -f "$work/secrets" "$work/plan.bin"
      echo "integration[$mode]: destroy failed; state kept in $work (TF_DATA_DIR=$work/.terraform): rerun the destroy from it, or delete the resources named $prefix by hand" >&2
      echo "integration[$mode]: resources named $prefix:" >&2
      list_leftovers >&2 || true
      exit 1
    fi
    destroyed=true
  fi
  local left
  if ! left=$(list_leftovers); then
    rm -rf "$work"
    exit 1
  fi
  if [ -n "$left" ]; then
    echo "integration[$mode]: FAIL: resources still named $prefix after destroy:" >&2
    echo "$left" >&2
    rm -rf "$work"
    exit 1
  fi
  log "no resource left under $prefix"
  rm -rf "$work"
  exit "$rc"
}
# An interrupted run exits with the signal status after the cleanup (never PASS).
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

init() { tf init -no-color -backend-config="path=$state" >/dev/null; }

# The two random passwords must appear in none of the given inputs (stdin).
# grep reads the secrets from a file descriptor, prints nothing, set -x is off.
assert_no_secret() {
  local what=$1
  if grep -aqF -f "$work/secrets"; then
    fail "a password appears in $what"
  fi
}

# The two random passwords must appear in no member of the saved plan file (a zip:
# grepping the raw file would be blind). The members are read in memory, nothing is
# extracted and nothing is printed.
assert_plan_file_clean() {
  python3 -I -c '
import sys, zipfile
secrets = [l.strip().encode() for l in open(sys.argv[2]) if l.strip()]
with zipfile.ZipFile(sys.argv[1]) as plan:
    for name in plan.namelist():
        data = plan.read(name)
        if any(s in data for s in secrets):
            sys.exit(1)
' "$1" "$work/secrets" || fail "a password appears in the saved plan file"
}

# Retries a command for up to $1 seconds (30 tries every 10 s by default).
retry() {
  local tries=$1 try
  shift
  for ((try = 1; try <= tries; try++)); do
    "$@" && return 0
    sleep 10
  done
  return 1
}

snapshot_ready() { scw mongodb snapshot get "$1" region=$region -o json | jq -e '.status == "ready"' >/dev/null; }
instance_json() { scw mongodb instance get "$1" region=$region -o json; }
bare_id() { printf '%s' "${1##*/}"; }

second_plan_empty() {
  local rc=0
  tf plan -no-color -detailed-exitcode >"$work/plan2.txt" || rc=$?
  [ "$rc" -eq 0 ] || {
    sed -n '/will be\|must be/,+12p' "$work/plan2.txt" | grep -vF -f "$work/secrets" >&2 || true
    fail "second plan is not empty (exit $rc)"
  }
  log "second plan empty"
}

# The endpoint DNS name has no A record: it carries SRV and TXT records, the
# mongodb+srv:// scheme. Prints "<target> <port>" of the first SRV record.
srv_target() { dig +short SRV "_mongodb._tcp.$1" | awk 'NR == 1 { sub(/\.$/, "", $4); print $4, $3 }' | grep .; }

tls_connect() { echo | openssl s_client -connect "$1:$2" -servername "$1" >"$work/tls-open.txt" 2>&1 && grep -q 'BEGIN CERTIFICATE' "$work/tls-open.txt"; }

# TLS handshake with the SRV target of the endpoint $1, the chain verified against
# the instance certificate $2 (a self-signed certificate without subject
# alternative name: the chain is checked, not the host name).
tls_handshake() {
  local host=$1 ca=$2 target port
  command -v dig >/dev/null || fail "dig is required for the SRV lookup of the endpoint"
  # The DNS records of a new endpoint can take a moment to answer.
  retry 12 srv_target "$host" >"$work/srv.txt" || fail "no SRV record for $host"
  read -r target port <"$work/srv.txt"
  retry 12 tls_connect "$target" "$port" || {
    sed -n '1,15p' "$work/tls-open.txt" >&2
    fail "no TLS answer from $target:$port"
  }
  echo | openssl s_client -connect "$target:$port" -servername "$target" -CAfile "$ca" -verify_return_error >"$work/tls.txt" 2>&1 || true
  grep -q 'Verification: OK\|Verify return code: 0' "$work/tls.txt" || {
    grep -E 'Verif|verify|depth|subject|issuer|CN' "$work/tls.txt" | head -15 >&2
    fail "TLS certificate of $target:$port not verified against the instance certificate"
  }
  log "TLS handshake verified against the instance certificate ($host)"
}

# Pings and optionally writes through mongosh with the credentials read from the
# environment by ping.js (mongosh --nodb --file): none is in argv.
mongo_ping() {
  local host=$1 ca=$2 user=$3 password=$4 write_db=${5:-}
  if ! command -v mongosh >/dev/null 2>&1; then
    log "SKIPPED ping: mongosh is not installed"
    return 0
  fi
  MONGO_HOST=$host MONGO_USER=$user MONGO_PASSWORD=$password MONGO_CA_FILE=$ca \
    MONGO_WRITE_DB=$write_db MONGO_RUN=$suffix \
    mongosh --nodb --quiet --file "$fixture/ping.js" >"$work/ping.log" 2>&1 ||
    {
      grep -vF -f "$work/secrets" "$work/ping.log" >&2 || true
      fail "mongosh ping of $host as $user failed"
    }
  log "authenticated ping${write_db:+ and write in $write_db} ok as $user ($host)"
}

assert_instance() {
  local id=$1 version_wanted=$2 json
  json=$(instance_json "$id")
  printf '%s' "$json" | jq -e --arg v "$version_wanted" '
    .status == "ready" and .version == $v and .node_amount == 1 and (.node_type | ascii_downcase) == "mgdb-play2-nano"' >/dev/null ||
    fail "instance $id is not ready with version $version_wanted, 1 node, mgdb-play2-nano"
  printf '%s' "$json" | jq -e '.snapshot_schedule.enabled == true and .snapshot_schedule.frequency_hours == 24 and .snapshot_schedule.retention_days == 7' >/dev/null ||
    fail "snapshot schedule of $id is not 24 h / 7 days enabled"
  log "instance $id ready, version $version_wanted, schedule 24 h / 7 days"
}

run_all() {
  init
  # Plan: the passwords must be absent from the plan JSON and the plan file.
  tf plan -no-color -out="$work/plan.bin" >"$work/plan.txt"
  tf show -no-color -json "$work/plan.bin" | assert_no_secret "the plan JSON"
  assert_plan_file_clean "$work/plan.bin"
  assert_no_secret "the plan output" <"$work/plan.txt"
  log "plan holds no password (plan JSON, plan file, plan output)"

  local started
  started=$(date +%s)
  tf apply -no-color -auto-approve "$work/plan.bin" >"$work/apply.log"
  log "applied in $(($(date +%s) - started)) s"
  tf state pull | assert_no_secret "the state"
  log "state holds no password"

  local id host ca
  id=$(bare_id "$(tf output -raw instance_id)")
  host=$(tf output -json public_endpoint | jq -r .dns_record)
  ca=$work/ca.pem
  tf output -raw instance_certificate >"$ca"

  assert_instance "$id" 8.0
  scw mongodb user list instance-id="$id" region=$region -o json |
    jq -e 'any(.[]; .name == "app" and any(.roles[]?; .role == "read_write" and .database_name == "app"))' >/dev/null ||
    fail "user app with read_write on app not found on the instance"
  log "user app has read_write on app"
  scw mongodb snapshot list instance-id="$id" region=$region -o json |
    jq -e --arg n "$prefix-keep" --arg e "$TF_VAR_snapshot_expires_at" 'any(.[]; .name == $n and (.expires_at | startswith($e[0:19])))' >/dev/null ||
    fail "manual snapshot $prefix-keep with its expiry not found"
  log "manual snapshot present with its expiry"

  tls_handshake "$host" "$ca"
  mongo_ping "$host" "$ca" admin "$admin_password"
  mongo_ping "$host" "$ca" app "$app_password" app

  second_plan_empty

  # The provider ignores the public endpoint after creation: the check must say so.
  tf plan -no-color -var public_endpoint=false >"$work/plan3.txt" || fail "plan with public_endpoint = false failed"
  grep -q 'STILL PUBLIC' "$work/plan3.txt" || fail "the STILL PUBLIC warning did not appear"
  log "public_endpoint = false on a public instance warns that the instance is STILL PUBLIC"

  # Restore step: wait for the manual snapshot, then create a second instance from it.
  local snap
  snap=$(tf output -raw snapshot_id)
  retry 60 snapshot_ready "$(bare_id "$snap")" ||
    fail "manual snapshot never became ready"
  export TF_VAR_restore_snapshot_id=$snap
  started=$(date +%s)
  tf apply -no-color -auto-approve >"$work/apply2.log"
  log "restored instance applied in $(($(date +%s) - started)) s"
  local rid rhost rca
  rid=$(bare_id "$(tf output -json restored | jq -r .instance_id)")
  rhost=$(tf output -json restored | jq -r .endpoint.dns_record)
  rca=$work/ca-restored.pem
  tf output -json restored | jq -r .certificate >"$rca"
  assert_instance "$rid" 8.0
  tls_handshake "$rhost" "$rca"
  # The restored instance keeps the users and passwords of the snapshot.
  mongo_ping "$rhost" "$rca" admin "$admin_password"
  tf state pull | assert_no_secret "the state after the restore"
  second_plan_empty

  started=$(date +%s)
  tf destroy -no-color -auto-approve >"$work/destroy.txt"
  destroyed=true
  log "destroyed in $(($(date +%s) - started)) s"
}

run_all
log "PASS"
