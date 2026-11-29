# Heartbeat monitoring for PagerDuty

Some failures don't announce themselves. A backup that never started doesn't throw an error. A Prometheus server that falls over can't tell you it has fallen over. You find out days later, usually from somebody else.

A heartbeat turns the question round. Instead of waiting for a system to say "I'm broken", you have it say "I'm fine" every minute or so, and you get paged when it goes quiet. When it starts talking again, the incident closes on its own.

This repo does that with PagerDuty Runbook Automation and nothing else. There's no runner to install and no extra service to host. We wrote it with teams leaving Opsgenie heartbeats in mind, but it suits anyone who has a Prometheus, or a cron job they'd hate to lose without noticing.

```mermaid
flowchart LR
    A[Your system<br/>sends a heartbeat<br/>every minute] --> B{Heartbeats<br/>still arriving?}
    B -->|Yes| C([Nothing happens])
    B -->|Stopped| D[PagerDuty incident<br/>opens]
    D --> E{Heartbeats<br/>back?}
    E -->|Yes| F([Incident resolves<br/>itself])
```

## What it's like to live with

While things are healthy you won't notice it. It sends nothing to PagerDuty at all.

When a heartbeat stops, you get one incident called `Heartbeat missed: <name>`, roughly five minutes after the last signal. Acknowledge it and it stays acknowledged, so nobody is paged a second time for the same outage. Once the heartbeat comes back, the incident resolves within a minute.

If somebody resolves the incident by hand while the thing is still down, it reopens on the next check. That's deliberate. It stops a real outage being waved away.

However long the outage runs, it costs you two PagerDuty events: one to open the incident and one to close it.

## Getting it running

Allow fifteen minutes. You need a Runbook Automation project and a PagerDuty service for the alerts to land on.

```bash
export RD_URL=https://your-instance.runbook.pagerduty.cloud
export RD_TOKEN=...            # Runbook Automation API token
export RD_PROJECT=monitoring

export HEARTBEAT_RBA_TOKEN=... # a read-only token the checks use day to day
export PD_API_KEY=...          # PagerDuty API key; read-only is fine
export PD_ROUTING_KEY=...      # integration key of the service to alert

scripts/install.sh prod-eu-prometheus nightly-backup
```

The names are up to you. For each one the installer prints a webhook URL, and that URL is where the heartbeats for that name get sent.

For Prometheus, that means one extra route in Alertmanager. There's an [example to copy](docs/setup.md#prometheus-and-alertmanager). For everything else there's a small command-line tool in `bin/`:

```bash
heartbeat exec nightly-backup -- ./backup.sh    # sends a heartbeat only if the backup worked
```

The installer leaves the schedule switched off, so nothing pages anyone while you're still wiring things up. Once `heartbeat status nightly-backup` says healthy, turn it on. The [setup guide](docs/setup.md) covers the whole thing, including doing it by hand in the UI if you'd rather not run a script.

## Things people ask

You don't need a runner. Every step runs server-side, on Runbook Automation SaaS or self-hosted. You do need the commercial product, though: the check relies on conditional steps, and open source Rundeck doesn't have them.

By default you'll hear about a dead heartbeat about five minutes after it stops. That's a four-minute window plus up to a minute for the next check. The window is set per heartbeat, so a job that runs once a day can be given a day.

On the PagerDuty side it needs a service to alert, that service's Events API v2 integration key, and an API key that can read incidents.

Every heartbeat in a project alerts the same PagerDuty service. If teams want their own, give each team its own project.

It is not a drop-in for the Opsgenie heartbeat API. It does the same job, but the URL and payload are different, so existing pingers have to be pointed at their new webhook.

## The rest of the docs

- [Setup](docs/setup.md) is the full install walkthrough, with the Alertmanager config.
- [Command-line tool](docs/cli.md) covers sending heartbeats from cron jobs, scripts and containers.
- [Operations](docs/operations.md) is for later: adding and removing heartbeats, and what to check when something looks off.
- [The jobs](docs/jobs.md) shows what's running inside your project, with flow charts.
- [Verification](docs/verification.md) lists what we tested and what we haven't.

## Working on this repo

```bash
make test    # offline tests
make lint    # shellcheck and YAML checks
```

MIT licensed. See [LICENSE](LICENSE).
