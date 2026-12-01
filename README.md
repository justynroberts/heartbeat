<p align="center">
  <img src="docs/images/banner.png" alt="PagerDuty Heartbeat Monitoring, built on Runbook Automation" width="100%">
</p>

# PagerDuty Heartbeat Monitoring

Heartbeat Monitoring tells you when a system that should be checking in has gone quiet. It opens a PagerDuty incident when the check-ins stop and resolves it when they come back.

It's built on PagerDuty Runbook Automation and is part of the PagerDuty reliability platform: Runbook Automation watches for the heartbeats, and PagerDuty Incident Management notifies whoever is on call. There's no runner to install and nothing extra to host.

If you're moving from Opsgenie heartbeats, start with [Migrating from Opsgenie](docs/migrating-from-opsgenie.md).

![Heartbeats arrive every minute, then stop. About five minutes later one PagerDuty incident opens. When heartbeats return, it resolves itself.](docs/images/outage-timeline.svg)

## What it's for

Most monitoring relies on the failing system to report its own failure. That doesn't work for the failures that produce no signal at all: a Prometheus server that has gone down and taken its alerts with it, a nightly backup that never started, a worker that hung without crashing.

A heartbeat covers those. The system says "I'm alive" on a timer, and you hear about it when it stops saying so.

## How it fits into PagerDuty

```mermaid
flowchart LR
    A["<b>Your systems</b><br/>Prometheus, backups,<br/>cron jobs, workers"] -->|heartbeat| B["<b>Runbook Automation</b><br/>records each heartbeat and<br/>checks for silence every minute"]
    B -->|only when something changes| C["<b>Incident Management</b><br/>one incident, routed to<br/>whoever is on call"]
    B -.->|optional| D["<b>Automated response</b><br/>run a job to restart,<br/>re-run or diagnose"]
```

Everything runs inside your Runbook Automation project, SaaS or self-hosted, as three ordinary jobs you can open and read. The incident lands on a PagerDuty service you choose, so your existing escalation policies, schedules and notification rules apply without any changes.

Because the check is a Runbook Automation job, a missed heartbeat doesn't have to stop at a notification. You can add a step that restarts the service, re-runs the job or gathers diagnostics for the responder. That step is yours to add; it isn't part of the default install.

## What you'll see

While things are healthy you won't notice it. It sends nothing to PagerDuty at all.

When a heartbeat stops, you get one incident called `Heartbeat missed: <name>`. Acknowledge it and it stays acknowledged, so nobody is notified a second time for the same outage. Once the heartbeat comes back, the incident resolves within a minute.

If somebody resolves the incident by hand while the system is still down, it reopens on the next check. That's deliberate. It stops a real outage being waved away.

## How quickly you're told

Out of the box, about five minutes after the last heartbeat. The check looks back four minutes and runs once a minute.

Two things change that number.

If the heartbeat comes from Prometheus through Alertmanager, allow about seven minutes from Prometheus dying. Alertmanager carries on sending for a few minutes after Prometheus stops talking to it. We measured this, and the [timeline is here](docs/verification.md#a-real-prometheus-and-alertmanager).

And you can set the wait yourself, per heartbeat, when you install. A job that runs once a day shouldn't alert after four minutes of silence:

```bash
scripts/install.sh prod-eu-prometheus nightly-backup=26h
```

[Choosing the window](docs/setup.md#choosing-the-window) explains how to pick a sensible value.

## Get started

It takes about fifteen minutes, in three steps. Nothing can alert until the third, so it's safe to stop partway.

```mermaid
flowchart LR
    A["<b>1. Install</b><br/>one command creates the jobs<br/>and a webhook per heartbeat"] --> B["<b>2. Send heartbeats</b><br/>point Alertmanager or the<br/>heartbeat tool at the webhook"]
    B --> C["<b>3. Switch on</b><br/>check they're arriving,<br/>then enable the schedule"]
```

You need a Runbook Automation project and a PagerDuty service for the incidents to land on.

```bash
export RD_URL=https://your-instance.runbook.pagerduty.cloud
export RD_TOKEN=...            # Runbook Automation API token
export RD_PROJECT=monitoring

export HEARTBEAT_RBA_TOKEN=... # a read-only token the checks use day to day
export PD_API_KEY=...          # PagerDuty API key; read-only is fine
export PD_ROUTING_KEY=...      # integration key of the service to alert

scripts/install.sh prod-eu-prometheus nightly-backup=26h
```

The names are up to you. For each one the installer prints a webhook URL, and that URL is where the heartbeats for that name get sent.

For Prometheus, that means one extra route in Alertmanager. There's an [example to copy](docs/setup.md#prometheus-and-alertmanager). For everything else there's a small command-line tool in `bin/`:

```bash
heartbeat exec nightly-backup -- ./backup.sh    # sends a heartbeat only if the backup worked
```

Once `heartbeat status nightly-backup` says healthy, turn the schedule on. The [setup guide](docs/setup.md) covers the whole thing. If you manage Runbook Automation with Terraform, there's a [Terraform sample](examples/terraform/) that does the same job.

## Find what you need

| I want to... | Read |
| --- | --- |
| Move my heartbeats over from Opsgenie | [Migrating from Opsgenie](docs/migrating-from-opsgenie.md) |
| Install it and send the first heartbeat | [Setup](docs/setup.md) |
| Set it up with Terraform instead of the script | [Terraform sample](examples/terraform/) |
| Send heartbeats from Prometheus | [Prometheus and Alertmanager](docs/setup.md#prometheus-and-alertmanager) |
| Send heartbeats from a cron job, script or container | [Command-line tool](docs/cli.md) |
| Change how long it waits before alerting | [Choosing the window](docs/setup.md#choosing-the-window) |
| Add or remove a heartbeat later | [Operations](docs/operations.md#adding-and-removing-heartbeats) |
| Work out why something alerted, or didn't | [Troubleshooting](docs/operations.md#troubleshooting) |
| See what's actually running in my project | [The jobs](docs/jobs.md) |
| Know what has been tested | [Verification](docs/verification.md) |

## Things people ask

You don't need a runner. Every step runs server-side, on Runbook Automation SaaS or self-hosted. You do need the commercial product, though: the check relies on conditional steps, and open source Rundeck doesn't have them.

On the PagerDuty side it needs a service to alert, that service's Events API v2 integration key, and an API key that can read incidents.

Every heartbeat in a project alerts the same PagerDuty service. If teams want their own, give each team its own project.

It costs you two PagerDuty events per outage, however long the outage runs: one to open the incident and one to close it.

## Support and licence

This is provided as is, under the [MIT licence](LICENSE), with no warranty of any kind. It is not an officially supported PagerDuty product: it isn't covered by PagerDuty Support, by any service level agreement, or by your PagerDuty contract.

Nothing here grants or implies any rights to PagerDuty products, services or trademarks beyond what the licence itself says. You need your own PagerDuty and Runbook Automation subscriptions to use it.
