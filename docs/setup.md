# Setup

This takes you from nothing to a heartbeat that pages someone. It's about fifteen minutes of work, and nothing can alert until the last step, so stopping halfway is fine.

## What to have ready

A Runbook Automation project to install into. Use a dedicated one if you can, because heartbeats generate a lot of executions (more on that in [Operations](operations.md#volume)).

Two Runbook Automation API tokens. One is for the installer and needs to import jobs, create webhooks and write to Key Storage. The other is the one the checks use every minute, and it only needs to read executions in the project. They can be the same token, but there's no reason to leave a powerful one sitting in Key Storage.

A PagerDuty REST API key. Read-only is enough; the check only uses it to look for an open incident.

The Events API v2 integration key from whichever PagerDuty service should receive the alerts.

## Running the installer

```bash
export RD_URL=https://your-instance.runbook.pagerduty.cloud   # no trailing slash
export RD_TOKEN=...
export RD_PROJECT=monitoring

export HEARTBEAT_RBA_TOKEN=...
export PD_API_KEY=...
export PD_ROUTING_KEY=...
# export PD_REGION=eu        # if your PagerDuty service is in the EU region
# export WEBHOOK_AUTH=1      # adds an authorization string to new webhooks; see below

scripts/install.sh prod-eu-prometheus prod-us-prometheus staging-prometheus
```

The arguments are the heartbeat names. Letters, digits, dots, dashes and underscores are allowed.

The script stores the three keys under `keys/project/<project>/`, imports the jobs with your instance URL filled in, creates a webhook for each name and prints the webhook URLs. If you leave any of the key variables unset it skips that key, which is handy if you'd rather create those entries yourself.

It also turns the sweep's schedule off. You'll turn it back on at the end.

You can run it again whenever you like. Jobs get updated in place and existing webhooks are left alone. Adding a heartbeat later is just running it again with a longer list.

## Sending heartbeats

### Prometheus and Alertmanager

Most Prometheus installs already have a `Watchdog` alert that fires permanently. Route it to the webhook:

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

There's a complete file in [examples/alertmanager.yml](../examples/alertmanager.yml).

Keep `group_interval` and `repeat_interval` the same. Alertmanager only re-sends on `group_interval` ticks, so whichever is larger is your real ping rate, and it's easy to think you're pinging every minute when you aren't.

Don't put an authorization string on a webhook that Alertmanager calls. We tried it. The webhook wants the string as the entire `Authorization` header, and Alertmanager always sends `Authorization: Bearer <something>`, which comes back as a 401. The long random token in the URL is the credential here, so treat the URL like a password.

### Everything else

Use the [command-line tool](cli.md), or just call the webhook:

```bash
curl -X POST -H 'Content-Type: application/json' -d '{}' "https://your-instance/api/46/webhook/<token>"
```

These callers can use an authorization string. Install with `WEBHOOK_AUTH=1` and send it as the whole header value, `Authorization: <string>`, with no `Bearer` in front.

## Switching it on

First make sure the heartbeats are actually arriving:

```bash
bin/heartbeat status prod-eu-prometheus
# prod-eu-prometheus: healthy (3 ping(s) inside 4n, last 2026-11-28T10:11:34Z)
```

When they all say healthy, enable the schedule on the Heartbeat Sweep job. The installer prints the API call for it, or you can flip the schedule toggle on the job in the UI.

If you switch it on before pings are flowing, every heartbeat will alert within a minute. That's the system doing its job, but it's a bad way to introduce it to your on-call.

## Trying it out

Stop one pinger, or disable its webhook, and wait about five minutes. You should get exactly one incident titled `Heartbeat missed: <name>`.

Acknowledge it and wait another minute or two. Nothing new should turn up.

Then put the pinger back. The incident should resolve within a minute without you touching it.

## Choosing the window

The `recent_filter` option on Heartbeat Check decides how far back a ping still counts. It defaults to `4n`.

The unit for minutes is `n`, not `m`. `m` means months, so `4m` would quietly never alert. This one caught us out.

Give it the ping interval plus a couple of spare intervals, so a single late ping doesn't page anyone. For a one-minute ping, `4n` leaves about three minutes of slack. Something that pings every five minutes wants around `15n`, and a job that runs once a day wants hours, say `26h`.

To set it for one heartbeat, add it to that heartbeat's step in the sweep: `-heartbeat nightly-sync -recent_filter 15n`.

## Doing it by hand

If you'd rather import through the UI, generate the job files first. This doesn't touch the API:

```bash
scripts/install.sh --render-only build prod-eu-prometheus prod-us-prometheus
```

(The files in `jobs/` are the same thing for three example names.)

Then:

1. In `heartbeat-check.yaml`, replace the `CHANGE-ME` base URL. If your project isn't called `heartbeat`, fix the Key Storage paths too, and for an EU service region change the two PagerDuty URLs.
2. Create three password entries in Key Storage: `keys/project/<project>/rba-api-token`, `pd-api-key` and `pd-routing-key`.
3. Import the three files into the project with Jobs, Upload Definition.
4. Create a webhook for each heartbeat using the Run Job handler, pointed at that heartbeat's ping job. It needs no payload mapping.
5. Turn the sweep's schedule off until pings are flowing.
