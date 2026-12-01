#!/usr/bin/env bash
# Install or update the heartbeat monitor in a Runbook Automation project.
# Safe to re-run: jobs are updated in place and existing webhooks are left alone.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  scripts/install.sh [--render-only <dir>] <name>[=<window>] [<name>[=<window>] ...]

Example:
  RD_URL=https://acme.runbook.pagerduty.cloud RD_TOKEN=... RD_PROJECT=monitoring \
    scripts/install.sh prod-eu-prometheus staging-prometheus nightly-backup=26h

A heartbeat alerts when nothing has arrived for its window. The default is 4n (four
minutes). Give a name its own with <name>=<window>: a number and a unit, where
n = minutes, h = hours, d = days, w = weeks. "m" means months and is rejected.

Required environment:
  RD_URL       Runbook Automation base URL, no trailing slash
  RD_TOKEN     API token that can import jobs, create webhooks and write Key Storage
  RD_PROJECT   Existing project to install into

Optional environment (each is stored in Key Storage when set, and skipped when not):
  HEARTBEAT_RBA_TOKEN   API token the Check job uses to read executions (read-only is enough)
  PD_API_KEY            PagerDuty REST API key (read-only is enough)
  PD_ROUTING_KEY        Events API v2 integration key of the service that receives alerts

Other options:
  PD_REGION=eu          Use the PagerDuty EU endpoints (default: us)
  WEBHOOK_AUTH=1        Give each new webhook an authorization string. Use this for the
                        heartbeat CLI. Leave it off for Alertmanager (see docs/setup.md)
  --render-only <dir>   Write the generated job files to <dir> and stop. Needs no API access

The sweep is installed with its schedule turned OFF, so nothing alerts before pings
are flowing. The script prints how to turn it on.
EOF
}

die() { echo "install: $*" >&2; exit 1; }

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RENDER_ONLY=""
ENVS=()
WINDOWS=()
while (( $# )); do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --render-only) RENDER_ONLY="${2:-}"; [[ -n "$RENDER_ONLY" ]] || die "--render-only needs a directory"; shift 2 ;;
    -*) die "unknown option $1" ;;
    *) name="${1%%=*}"; window=""
       [[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$ ]] || die "invalid heartbeat name: $name"
       if [[ "$1" == *=* ]]; then
         window="${1#*=}"
         [[ "$window" =~ ^[1-9][0-9]*[m]$ ]] && die "window '$window' for $name means months. Use n for minutes, for example ${window%m}n"
         [[ "$window" =~ ^[1-9][0-9]*[nhdw]$ ]] || die "invalid window '$window' for $name. Use a number and a unit: n = minutes, h = hours, d = days, w = weeks"
       fi
       ENVS+=("$name"); WINDOWS+=("$window"); shift ;;
  esac
done
(( ${#ENVS[@]} )) || { usage >&2; exit 1; }

# ---------------------------------------------------------------- render
# The files in jobs/ are working examples for three environments. The ping job and the
# sweep step for prod-eu-prometheus are used as the pattern for every name given here.
OUT="${RENDER_ONLY:-$(mktemp -d)}"
mkdir -p "$OUT"
[[ -n "$RENDER_ONLY" ]] || trap 'rm -rf "$OUT"' EXIT

ping_pattern=$(awk 'NR>1 && /^- defaultTab:/{exit} {print}' "$ROOT/jobs/heartbeat-ping-jobs.yaml")
: > "$OUT/heartbeat-ping-jobs.yaml"
for e in "${ENVS[@]}"; do
  printf '%s\n' "${ping_pattern//prod-eu-prometheus/$e}" >> "$OUT/heartbeat-ping-jobs.yaml"
done

{
  awk '{print} /^    commands:/{exit}' "$ROOT/jobs/heartbeat-sweep.yaml"
  step=$(awk '/^    commands:/{f=1;next} f && /^      - description:/{n++} f && n==1{print}' "$ROOT/jobs/heartbeat-sweep.yaml")
  q="'"
  for i in "${!ENVS[@]}"; do
    e="${ENVS[$i]}"; w="${WINDOWS[$i]}"; s="${step//prod-eu-prometheus/$e}"
    [[ -n "$w" ]] && s="${s/-heartbeat $e$q/-heartbeat $e -recent_filter $w$q}"
    printf '%s\n' "$s"
  done
  awk '/^    keepgoing:/{f=1} f{print}' "$ROOT/jobs/heartbeat-sweep.yaml"
} > "$OUT/heartbeat-sweep.yaml"

if [[ -n "$RENDER_ONLY" ]]; then
  cp "$ROOT/jobs/heartbeat-check.yaml" "$OUT/heartbeat-check.yaml"
  echo "Rendered job files for ${#ENVS[@]} heartbeat(s) in $OUT"
  exit 0
fi

# ---------------------------------------------------------------- API helpers
: "${RD_URL:?install: set RD_URL}" "${RD_TOKEN:?install: set RD_TOKEN}" "${RD_PROJECT:?install: set RD_PROJECT}"
RD_URL="${RD_URL%/}"
API="$RD_URL/api/46"
api() { curl -sS --max-time 60 -H "X-Rundeck-Auth-Token: $RD_TOKEN" -H 'Accept: application/json' "$@"; }
field() { tr -d '\n' | { grep -o "\"$1\":\"[^\"]*\"" || true; } | head -1 | cut -d'"' -f4; }

api "$API/project/$RD_PROJECT" | grep -q "\"name\":\"$RD_PROJECT\"" \
  || die "project '$RD_PROJECT' not found at $RD_URL, or the token cannot read it"

# ---------------------------------------------------------------- Key Storage
store_key() { # <name> <value>
  local path="$API/storage/keys/project/$RD_PROJECT/$1" code
  for method in POST PUT; do
    code=$(printf '%s' "$2" | api -o /dev/null -w '%{http_code}' -X "$method" \
      -H 'Content-Type: application/x-rundeck-data-password' --data-binary @- "$path")
    [[ "$code" == 20[01] ]] && { echo "  key stored: keys/project/$RD_PROJECT/$1"; return; }
  done
  die "could not store key $1 (HTTP $code)"
}
echo "Key Storage"
stored=0
[[ -n "${HEARTBEAT_RBA_TOKEN:-}" ]] && { store_key rba-api-token "$HEARTBEAT_RBA_TOKEN"; stored=1; }
[[ -n "${PD_API_KEY:-}" ]]          && { store_key pd-api-key "$PD_API_KEY"; stored=1; }
[[ -n "${PD_ROUTING_KEY:-}" ]]      && { store_key pd-routing-key "$PD_ROUTING_KEY"; stored=1; }
(( stored )) || echo "  nothing to store (no key variables set)"

# ---------------------------------------------------------------- jobs
pd_api=https://api.pagerduty.com
pd_events=https://events.pagerduty.com/v2/enqueue
if [[ "${PD_REGION:-us}" == eu ]]; then
  pd_api=https://api.eu.pagerduty.com
  pd_events=https://events.eu.pagerduty.com/v2/enqueue
fi
sed -e "s#https://CHANGE-ME.runbook.pagerduty.cloud#$RD_URL#" \
    -e "s#keys/project/heartbeat/#keys/project/$RD_PROJECT/#" \
    -e "s#value: 'https://api.pagerduty.com'#value: '$pd_api'#" \
    -e "s#value: 'https://events.pagerduty.com/v2/enqueue'#value: '$pd_events'#" \
    "$ROOT/jobs/heartbeat-check.yaml" > "$OUT/heartbeat-check.yaml"

import() { # <file>
  local res
  res=$(api -X POST -H 'Content-Type: application/yaml' --data-binary @"$OUT/$1" \
    "$API/project/$RD_PROJECT/jobs/import?fileformat=yaml&dupeOption=update")
  if grep -q '"failed":\[\]' <<<"$(tr -d ' \n' <<<"$res")"; then
    echo "  imported: $1"
  else
    die "import of $1 failed: $(field error <<<"$res")"
  fi
  LAST_IMPORT="$res"
}
echo "Jobs"
import heartbeat-ping-jobs.yaml
PING_IMPORT="$LAST_IMPORT"
import heartbeat-check.yaml
import heartbeat-sweep.yaml
SWEEP_ID=$(field id <<<"$LAST_IMPORT")
api -o /dev/null -X POST "$API/job/$SWEEP_ID/schedule/disable"

# ---------------------------------------------------------------- webhooks
echo "Webhooks"
me=$(api "$API/user/info" | field login)
roles=$(api "$API/user/roles" | tr -d '\n ' | sed -n 's/.*"roles":\[\([^]]*\)\].*/\1/p' | tr -d '"')
[[ -n "$me" && -n "$roles" ]] || die "could not read the token's user and roles"
existing=$(api "$RD_URL/api/46/project/$RD_PROJECT/webhooks" | tr -d '\n')
auth=false; [[ "${WEBHOOK_AUTH:-0}" == 1 ]] && auth=true

for e in "${ENVS[@]}"; do
  name="heartbeat-$e"
  job_id=$(tr -d '\n' <<<"$PING_IMPORT" | { grep -o "{[^{}]*\"name\":\"heartbeat-ping-$e\"[^{}]*}" || true; } | head -1 | field id)
  [[ -n "$job_id" ]] || die "could not find the imported ping job for $e"
  secret=""
  if ! grep -q "\"name\":\"$name\"" <<<"$existing"; then
    res=$(api -X POST -H 'Content-Type: application/json' "$API/project/$RD_PROJECT/webhook" \
      -d "{\"name\":\"$name\",\"project\":\"$RD_PROJECT\",\"user\":\"$me\",\"roles\":\"$roles\",\"eventPlugin\":\"webhook-run-job\",\"useAuth\":$auth,\"enabled\":true,\"config\":{\"jobId\":\"$job_id\"}}")
    grep -q 'Saved webhook' <<<"$res" || die "could not create webhook $name: ${res:0:200}"
    existing=$(api "$API/project/$RD_PROJECT/webhooks" | tr -d '\n')
    if [[ "$auth" == true ]]; then
      # The authorization string can only be switched on by updating an existing webhook.
      ids=$(grep -o "\"id\":[0-9]*,\"uuid\":\"[^\"]*\",\"name\":\"$name\"" <<<"$existing" | head -1 || true)
      wid="${ids#\"id\":}"; wid="${wid%%,*}"; wuuid=$(field uuid <<<"$ids")
      res=$(api -X POST -H 'Content-Type: application/json' "$API/project/$RD_PROJECT/webhook/$wid" \
        -d "{\"id\":$wid,\"uuid\":\"$wuuid\",\"name\":\"$name\",\"project\":\"$RD_PROJECT\",\"user\":\"$me\",\"roles\":\"$roles\",\"eventPlugin\":\"webhook-run-job\",\"useAuth\":true,\"regenAuth\":true,\"enabled\":true,\"config\":{\"jobId\":\"$job_id\"}}")
      secret=$(field generatedSecurityString <<<"$res")
      [[ -n "$secret" ]] || die "webhook $name was created, but its authorization string could not be set: ${res:0:200}"
    fi
    state=created
  else
    state=exists
  fi
  token=$(grep -o "\"name\":\"$name\"[^{}]*\"authToken\":\"[^\"]*\"" <<<"$existing" | head -1 | field authToken || true)
  [[ -n "$token" ]] || die "could not read the webhook token for $name"
  echo "  $e ($state)"
  echo "    url: $API/webhook/$token#$name"
  if [[ -n "$secret" ]]; then echo "    authorization string (shown once): $secret"; fi
done

cat <<EOF

Installed ${#ENVS[@]} heartbeat(s) in project '$RD_PROJECT'. The sweep schedule is OFF.

Next:
  1. Point each pinger (Alertmanager route or the heartbeat CLI) at its webhook URL.
  2. Confirm pings arrive:   RD_URL=$RD_URL RD_PROJECT=$RD_PROJECT bin/heartbeat status <name>
  3. Turn the sweep on:      curl -sS -X POST -H "X-Rundeck-Auth-Token: \$RD_TOKEN" $API/job/$SWEEP_ID/schedule/enable
EOF
