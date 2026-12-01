# Heartbeat monitoring for PagerDuty

Get a PagerDuty incident when a system that should be checking in goes quiet, and have that incident resolve on its own when the check-ins come back.

![Heartbeats arrive every minute, then stop. About five minutes later one PagerDuty incident opens. When heartbeats return, it resolves itself.](docs/images/outage-timeline.svg)

Each system sends a heartbeat every minute or so: a Prometheus server, a nightly backup, any cron job you want to keep an eye on. This repo watches for those heartbeats using PagerDuty Runbook Automation and nothing else. There's no runner to install and no extra service to host. We wrote it with teams leaving Opsgenie heartbeats in mind, but it suits anyone with a Prometheus or a scheduled job to watch.

## What you'll see

While things are healthy you won't notice it. It sends nothing to PagerDuty at all.

When a heartbeat stops, you get one incident called `Heartbeat missed: <name>`. Acknowledge it and it stays acknowledged, so nobody is notified a second time for the same outage. Once the heartbeat comes back, the incident resolves within a minute.

If somebody resolves the incident by hand while the thing is still down, it reopens on the next check. That's deliberate. It stops a real outage being waved away.

## How quickly you're told

Out of the box, about five minutes after the last heartbeat. The check looks back four minutes and runs once a minute.

Two things change that number.

If the heartbeat comes from Prometheus through Alertmanager, allow about seven minutes from Prometheus dying. Alertmanager carries on sending for a few minutes after Prometheus stops talking to it. We measured this, and the [timeline is here](docs/verification.md#a-real-prometheus-and-alertmanager).

And you can set the wait yourself, per heartbeat, when you install. A job that runs once a day shouldn't alert after four minutes of silence:

```bash
scripts/install.sh prod-eu-prometheus nightly-backup=26h
```

[Choosing the window](docs/setup.md#choosing-the-window) explains how to pick a sensible value.

## Set it up

It takes about fifteen minutes, in three steps. Nothing can alert until the third, so it's safe to stop partway.

```mermaid
flowchart LR
    A["<b>1. Install</b><br/>one command creates the jobs<br/>and a webhook per heartbeat"] --> B["<b>2. Send heartbeats</b><br/>point Alertmanager or the<br/>heartbeat tool at the webhook"]
    B --> C["<b>3. Switch on</b><br/>check they're arriving,<br/>then enable the schedule"]
```

You need a Runbook Automation project and a PagerDuty service for the alerts to land on.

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

Once `heartbeat status nightly-backup` says healthy, turn the schedule on. The [setup guide](docs/setup.md) covers the whole thing, including doing it by hand in the UI if you'd rather not run a script.

## Find what you need

| I want to... | Read |
| --- | --- |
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

It is not a drop-in for the Opsgenie heartbeat API. It does the same job, but the URL and payload are different, so existing pingers have to be pointed at their new webhook.

## Working on this repo

```bash
make test    # offline tests
make lint    # shellcheck and YAML checks
```

MIT licensed. See [LICENSE](LICENSE).
