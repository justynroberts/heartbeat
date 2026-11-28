# Setup

This guide takes you from nothing to a working heartbeat alert. Allow about 15 minutes.

1. [Gather what you need](#before-you-start)
2. [Run the installer](#install-with-the-script)
3. [Send heartbeats](#connect-the-pingers) from Prometheus or anything else
4. [Check they arrive, then switch on](#confirm-then-switch-on)
5. [Prove it works](#test-it) with a practice outage

Nothing alerts until step 4, so it is safe to stop part-way.

## Before you start

| You need | Used for | Minimum access |
| --- | --- | --- |
| A Runbook Automation project | Holds the jobs, webhooks and keys | A dedicated project is best, see [Operations](operations.md#volume) |
| Runbook Automation API token (install) | Running the installer | Import jobs, create webhooks, write Key Storage |
| Runbook Automation API token (runtime) | The check reads ping history with it | Read executions in the project |
| PagerDuty REST API key | The check looks for an open incident | Read-only |
| PagerDuty Events API v2 integration key | Trigger and resolve | From the service that should receive heartbeat alerts |

## Install with the script

```bash
export RD_URL=https://your-instance.runbook.pagerduty.cloud   # no trailing slash
export RD_TOKEN=...
export RD_PROJECT=monitoring

export HEARTBEAT_RBA_TOKEN=...
export PD_API_KEY=...
export PD_ROUTING_KEY=...
# export PD_REGION=eu        # for a PagerDuty EU service region
# export WEBHOOK_AUTH=1      # add an authorization string to new webhooks (CLI pingers only)

scripts/install.sh prod-eu-prometheus prod-us-prometheus staging-prometheus
```

Names may contain letters, digits, dot, dash and underscore.

What it does:

1. Stores the three keys in Key Storage under `keys/project/<project>/`. Any key variable you leave unset is skipped, so you can create those entries yourself instead.
2. Imports one `heartbeat-ping-<name>` job per name, plus `Heartbeat Check` and `Heartbeat Sweep`, with your instance URL and PagerDuty region filled in.
3. Creates one webhook per name and prints its URL.
4. Leaves the sweep schedule **off**.

It is safe to run again. Jobs are updated in place and existing webhooks are kept. Running it with a longer list of names is how you add heartbeats later.

## Connect the pingers

### Prometheus and Alertmanager

Most Prometheus installs already have an always-firing `Watchdog` alert. Route it to the webhook:

```yaml
route:
  routes:
    - receiver: pd-heartbeat
      matchers:
        - alertname = "Watchdog"
      group_wait: 0s
      group_interval: 1m
      repeat_interval: 1m

receivers:
  - name: pd-heartbeat
    webhook_configs:
      - url: https://your-instance/api/46/webhook/<token>#heartbeat-prod-eu-prometheus
        send_resolved: false
```

A complete example is in [examples/alertmanager.yml](../examples/alertmanager.yml).

Two things to get right:

- **Set `group_interval` and `repeat_interval` to the same value.** Alertmanager only re-sends on `group_interval` ticks, so the larger of the two is the real ping rate.
- **Do not put an authorization string on a webhook that Alertmanager calls.** The webhook expects the string as the entire `Authorization` header. Alertmanager always sends `Authorization: <type> <credentials>`, for example `Bearer abc`, which the webhook rejects with HTTP 401. The long random token in the webhook URL is the credential, so treat the URL as a secret.

### Cron jobs, scripts and everything else

Use the [CLI](cli.md), or call the webhook directly:

```bash
curl -X POST -H 'Content-Type: application/json' -d '{}' "https://your-instance/api/46/webhook/<token>"
```

For these you can use an authorization string (`WEBHOOK_AUTH=1` at install time). Send it as the whole header value: `Authorization: <string>`, with no `Bearer` prefix.

## Confirm, then switch on

```bash
bin/heartbeat status prod-eu-prometheus
# prod-eu-prometheus: healthy (3 ping(s) inside 4n, last 2026-11-28T10:11:34Z)
```

When every heartbeat reports healthy, enable the schedule on **Heartbeat Sweep** (the installer prints the API call, or use the job's schedule toggle in the UI). If you switch it on before pings are flowing, every heartbeat will alert within a minute. That is the system working.

## Test it

1. Stop one pinger, or disable its webhook.
2. Wait for the window plus a minute. Expect exactly one incident titled `Heartbeat missed: <name>`.
3. Acknowledge it and wait another minute. Nothing new should arrive.
4. Restore the pinger. The incident resolves within a minute.

## Choosing the window

The `recent_filter` option on Heartbeat Check is how far back a ping counts. The default is `4n`.

- The unit letter for minutes is **`n`**. `m` means months, so `4m` would never alert.
- Make it at least the ping interval plus two more intervals, so one late ping does not page anyone. For a one-minute ping, `4n` gives about three minutes of grace.
- A ping every 5 minutes wants about `15n`. Pass it per heartbeat in the sweep step: `-heartbeat nightly-sync -recent_filter 15n`.
- For a job that runs once a day, use hours: `26h`.

## Manual install

If you would rather import by hand:

1. Generate the job files for your names, with no API access needed:
   ```bash
   scripts/install.sh --render-only build prod-eu-prometheus prod-us-prometheus
   ```
   The files in `jobs/` are the same thing for three example names.
2. In `heartbeat-check.yaml`, change the `CHANGE-ME` base URL, and the Key Storage paths if your project is not called `heartbeat`. For an EU service region, change the two PagerDuty URLs.
3. Create three Key Storage password entries: `keys/project/<project>/rba-api-token`, `pd-api-key` and `pd-routing-key`.
4. Import the three files into the project (Jobs, Upload Definition).
5. Create one webhook per heartbeat with the **Run Job** handler pointing at that heartbeat's ping job. No payload mapping is needed.
6. Disable the sweep's schedule until pings are flowing.
