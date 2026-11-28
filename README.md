# Heartbeat monitoring with Runbook Automation and PagerDuty

A dead man's switch for anything that can call a URL on a timer. Something pings every minute or so. If the pings stop, PagerDuty opens an incident. When they come back, the incident resolves itself.

It is built from three Runbook Automation jobs and nothing else: no runner, no new service to host, no scripts, no database. If you are moving off Opsgenie heartbeats, this covers the same need.

## What you get

- **An alert when a heartbeat goes quiet.** One PagerDuty incident per heartbeat, however long the outage lasts.
- **Automatic resolve** within a minute of the pings returning.
- **No noise while healthy.** A healthy check reads two APIs and sends no events. A full outage costs two events: one trigger, one resolve.
- **No re-paging.** An acknowledged incident stays acknowledged. If someone resolves it by hand while pings are still missing, it re-opens on the next check.
- **Coverage of the whole path.** For Prometheus, the ping only arrives if Prometheus, Alertmanager and the network between them and Runbook Automation all work, so a missed heartbeat catches the monitoring pipeline itself dying.

## How it works

```
pinger (Alertmanager Watchdog, cron job, CLI)
   └─> webhook ─> job heartbeat-ping-<name>        does nothing; each run is one ping

every minute: Heartbeat Sweep ─> Heartbeat Check, once per heartbeat
   1. count successful pings in the last few minutes     (Runbook Automation API)
   2. count open incidents with key heartbeat-<name>     (PagerDuty REST API)
   3. no pings and nothing open   -> send trigger        (PagerDuty Events API)
   4. pings and an incident open  -> send resolve
      anything else               -> do nothing
```

| Recent pings | Open incident | Action |
| --- | --- | --- |
| None | None | Trigger, dedup key `heartbeat-<name>` |
| None | Open or acknowledged | Nothing, already alerting |
| Some | Open or acknowledged | Resolve |
| Some | None | Nothing, healthy |

Flow charts of both paths are in [The jobs](docs/jobs.md).

There is no state to store or keep in sync. The ping job's execution history is the heartbeat state, and PagerDuty is the alert state.

## Quick start

You need a Runbook Automation project, an API token for it, a PagerDuty REST API key (read-only is enough) and the Events API v2 integration key of the service that should receive the alerts.

```bash
export RD_URL=https://your-instance.runbook.pagerduty.cloud
export RD_TOKEN=...            # can import jobs, create webhooks, write Key Storage
export RD_PROJECT=monitoring

export HEARTBEAT_RBA_TOKEN=... # read-only token the check uses to read executions
export PD_API_KEY=...
export PD_ROUTING_KEY=...

scripts/install.sh prod-eu-prometheus prod-us-prometheus staging-prometheus
```

The installer stores the three keys, imports the jobs, creates one webhook per heartbeat and prints each webhook URL. The sweep is installed switched off, so nothing alerts until you have pings flowing and turn it on.

Then:

1. Point each pinger at its webhook URL. See [Setup](docs/setup.md) for the Alertmanager route, or use the [CLI](docs/cli.md) for cron jobs and scripts.
2. Confirm pings are arriving: `bin/heartbeat status prod-eu-prometheus`
3. Turn the sweep schedule on. The installer prints the command.

Prefer to do it by hand in the UI? [Setup](docs/setup.md) has the manual steps.

## The CLI

`bin/heartbeat` is a small bash script, with curl as its only dependency, for anything that is not Prometheus.

```bash
heartbeat ping nightly-backup                      # send one heartbeat
heartbeat exec nightly-backup -- ./backup.sh       # ping only if the command succeeds
heartbeat status nightly-backup                    # healthy or MISSED; exit code 1 when missed
heartbeat check nightly-backup                     # run the check now instead of waiting
```

Details are in [docs/cli.md](docs/cli.md).

## Documentation

| Page | For |
| --- | --- |
| [The jobs](docs/jobs.md) | Flow charts of how the jobs connect and what the check decides |
| [Setup](docs/setup.md) | Installing, the Alertmanager route, manual import, choosing the window |
| [CLI](docs/cli.md) | Sending heartbeats from cron jobs and scripts |
| [Operations](docs/operations.md) | Adding and removing heartbeats, volume, credentials, troubleshooting |
| [Verification](docs/verification.md) | What was tested, on which version, and what was not |

## Requirements and limits

- **Runbook Automation (commercial).** The check uses conditional steps, which are not in open source Rundeck. It runs on Runbook Automation SaaS with no runner and no local script execution, and on self-hosted. See [Verification](docs/verification.md).
- **One PagerDuty service per Check job.** All heartbeats checked by one Check job alert into the same service. For per-team services, install into separate projects.
- **Not the Opsgenie heartbeat API.** Existing Opsgenie pingers have to be repointed at a webhook; the URL and payload are different.
- **Detection time** is the window (4 minutes by default) plus up to one minute for the next sweep.

## Development

```bash
make test    # offline tests: CLI against a mock server, installer rendering
make lint    # shellcheck and YAML parse
```

## Licence

MIT. See [LICENSE](LICENSE).
