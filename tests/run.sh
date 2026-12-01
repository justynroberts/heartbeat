#!/usr/bin/env bash
# Offline tests: the CLI against a local mock server, and the installer's rendering.
# Usage: tests/run.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HB="$ROOT/bin/heartbeat"
TMP="$(mktemp -d)"
PORT="${HEARTBEAT_TEST_PORT:-18473}"
pass=0; fail=0

python3 "$ROOT/tests/mock_server.py" "$PORT" & SERVER=$!
trap 'kill $SERVER 2>/dev/null; rm -rf "$TMP"' EXIT
for _ in $(seq 50); do curl -s -o /dev/null "http://127.0.0.1:$PORT/up" && break; sleep 0.1; done

# t <description> <expected exit code> <expected output substring> <command...>
t() {
  local desc="$1" want_rc="$2" want_out="$3"; shift 3
  local out rc
  out=$("$@" 2>&1); rc=$?
  if [[ "$rc" == "$want_rc" && "$out" == *"$want_out"* ]]; then
    pass=$((pass+1)); echo "ok    $desc"
  else
    fail=$((fail+1)); echo "FAIL  $desc"; echo "      rc=$rc (want $want_rc) output: $out"
  fi
}

BASE="http://127.0.0.1:$PORT"
cat > "$TMP/config" <<EOF
# name url secret
open-hook    $BASE/api/46/webhook/open
secure-hook  $BASE/api/46/webhook/secure s3cret
bad-secret   $BASE/api/46/webhook/secure wrong
busy-hook    $BASE/api/46/webhook/busy
EOF
export HEARTBEAT_CONFIG="$TMP/config"
unset HEARTBEAT_WEBHOOK_URL HEARTBEAT_WEBHOOK_SECRET

t "ping without authorization"           0 "ping sent: open-hook"        "$HB" ping open-hook
t "ping sends the raw authorization"     0 "ping sent: secure-hook"      "$HB" ping secure-hook
t "ping with a wrong secret fails"       2 "HTTP 400"                    "$HB" ping bad-secret
t "overlapping ping is not a failure"    0 "ping already in flight"      "$HB" ping busy-hook
t "unknown heartbeat fails"              2 "no webhook for"              "$HB" ping nope
t "invalid name is rejected"             2 "invalid heartbeat name"      "$HB" ping 'bad name;rm'
t "env var overrides the config file"    0 "ping sent: anything"         env HEARTBEAT_WEBHOOK_URL="$BASE/api/46/webhook/open" "$HB" ping anything
t "exec pings after success"             0 "ping sent: open-hook"        "$HB" exec open-hook -- true
t "exec keeps the command's exit code"   3 "no ping sent"                "$HB" exec open-hook -- sh -c 'exit 3'
t "exec succeeds even if the ping fails" 0 "the ping failed"             "$HB" exec bad-secret -- true
t "exec needs a command"                 2 "needs a command"             "$HB" exec open-hook --

export RD_URL="$BASE" RD_TOKEN=test-token RD_PROJECT=demo
t "status healthy"                       0 "alive: healthy (2 ping(s)"   "$HB" status alive
t "status missed exits 1"                1 "dead: MISSED"                "$HB" status dead
t "status shows the last ping time"      1 "last 2026-01-01T00:00:00Z"   "$HB" status dead
t "status rejects a bad token"           2 "unexpected API response"     env RD_TOKEN=nope "$HB" status alive
t "check starts the job"                 0 "/execution/show/42"          "$HB" check alive
t "status needs RD_URL"                  1 "set RD_URL"                  env -u RD_URL "$HB" status alive

"$ROOT/scripts/install.sh" --render-only "$TMP/out" one two >/dev/null
t "render: one ping job per name"        0 "2"  grep -c "^  name: 'heartbeat-ping-" "$TMP/out/heartbeat-ping-jobs.yaml"
t "render: one sweep step per name"      0 "2"  grep -c "args: '-heartbeat " "$TMP/out/heartbeat-sweep.yaml"
t "render: no example names left"        1 ""   grep -r "prod-eu-prometheus" "$TMP/out/heartbeat-ping-jobs.yaml" "$TMP/out/heartbeat-sweep.yaml"
t "render: rejects bad names"            1 "invalid heartbeat name" "$ROOT/scripts/install.sh" --render-only "$TMP/x" 'a b'
"$ROOT/scripts/install.sh" --render-only "$TMP/win" one two=26h >/dev/null
t "render: default window adds no option"  0 "1"  grep -c "args: '-heartbeat one'" "$TMP/win/heartbeat-sweep.yaml"
t "render: per-heartbeat window"           0 "1"  grep -c "args: '-heartbeat two -recent_filter 26h'" "$TMP/win/heartbeat-sweep.yaml"
t "render: window stays out of job names"  0 "1"  grep -c "^  name: 'heartbeat-ping-two'" "$TMP/win/heartbeat-ping-jobs.yaml"
t "render: rejects months as a window"     1 "means months" "$ROOT/scripts/install.sh" --render-only "$TMP/x" 'a=4m'
t "render: rejects a malformed window"     1 "invalid window" "$ROOT/scripts/install.sh" --render-only "$TMP/x" 'a=soon'

echo
echo "$pass passed, $fail failed"
(( fail == 0 ))
