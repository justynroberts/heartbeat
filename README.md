# Heartbeat monitoring for PagerDuty

**Get paged when something that should be running goes quiet.**

Most monitoring tells you when something is wrong. A heartbeat tells you when something has stopped telling you anything at all: the nightly backup that never started, the Prometheus server that died and took its own alerts with it, the queue worker that hung without an error.

Each thing you care about sends a small "I'm alive" signal on a timer. If the signals stop, PagerDuty opens an incident. When they start again, the incident closes itself.

It runs entirely inside PagerDuty Runbook Automation. There is nothing new to host, and no runner or agent to install.

```mermaid
flowchart LR
    A[Your system<br/>sends a heartbeat<br/>every minute] --> B{Heartbeats<br/>still arriving?}
    B -->|Yes| C([Nothing happens])
    B -->|Stopped| D[PagerDuty incident<br/>opens]
    D --> E{Heartbeats<br/>back?}
    E -->|Yes| F([Incident resolves<br/>itself])
```

## Is this for you?

It is a good fit if you:

- run Prometheus and want to know when the monitoring pipeline itself goes down
- have scheduled jobs (backups, exports, syncs) where "it didn't run" is the failure you fear
- are moving from Opsgenie and need a replacement for Opsgenie heartbeats
- already use PagerDuty and Runbook Automation and would rather not add another tool

## What your team will experience

| When | What happens |
| --- | --- |
| Everything is healthy | Nothing. No incidents, no events, no noise |
| A heartbeat goes quiet | One incident, titled `Heartbeat missed: <name>`, about five minutes after the last signal |
| Someone acknowledges it | It stays acknowledged. Nobody is paged again for the same outage |
| The heartbeat returns | The incident resolves within a minute, with no action needed |
| It is still down after someone resolved it by hand | It re-opens, so a real outage cannot be dismissed by accident |

An outage of any length produces one incident and costs two PagerDuty events: one to open it, one to close it.

## Get started

You will need about 15 minutes, a Runbook Automation project, and a PagerDuty service for the alerts to land on.

**1. Install.** Give the installer the names of the things you want to watch:

```bash
export RD_URL=https://your-instance.runbook.pagerduty.cloud
export RD_TOKEN=...            # Runbook Automation API token
export RD_PROJECT=monitoring

export HEARTBEAT_RBA_TOKEN=... # a read-only token for day-to-day checks
export PD_API_KEY=...          # PagerDuty API key, read-only is enough
export PD_ROUTING_KEY=...      # integration key of the service to alert

scripts/install.sh prod-eu-prometheus nightly-backup
```

It prints one web address (a webhook URL) for each name.

**2. Send heartbeats to those addresses.**

- *Prometheus:* add one route to Alertmanager. [Copy the example](docs/setup.md#prometheus-and-alertmanager).
- *Anything else:* use the included command-line tool.
  ```bash
  heartbeat exec nightly-backup -- ./backup.sh    # signals only if the backup succeeds
  ```

**3. Switch it on.** Check the signals are arriving, then enable the schedule:

```bash
bin/heartbeat status nightly-backup
# nightly-backup: healthy (1 ping(s) inside 4n, last 2026-11-28T02:00:41Z)
```

Nothing alerts until you switch it on, so you can set up at your own pace. The full walkthrough, including doing it by hand in the UI, is in the [Setup guide](docs/setup.md).

## Guides

| Guide | Read it when |
| --- | --- |
| [Setup](docs/setup.md) | You are installing for the first time, or connecting Alertmanager |
| [Command-line tool](docs/cli.md) | You want heartbeats from cron jobs, scripts or containers |
| [Operations](docs/operations.md) | You are adding or removing heartbeats, or something is not behaving |
| [The jobs](docs/jobs.md) | You want to see how it works inside, with flow charts |
| [Verification](docs/verification.md) | You want to know exactly what has been tested |

## Common questions

**Do we need a runner?**
No. Every step runs server-side, on Runbook Automation SaaS or self-hosted.

**How quickly will we know?**
By default about five minutes after the last heartbeat: a four-minute window, plus up to a minute for the next check. The window is adjustable per heartbeat, so a daily job can be given a day.

**Will it create noise or use up our event allowance?**
No. Healthy checks only read; they send no events. You pay two events per outage.

**What does it need from PagerDuty?**
A service to alert, that service's Events API v2 integration key, and an API key that can read incidents.

**Does it need the commercial product?**
Yes. It uses conditional steps, which are part of Runbook Automation and not open source Rundeck.

**Can different teams get their own alerts?**
Yes. All heartbeats in one project alert the same PagerDuty service, so give each team its own project.

**Is it a drop-in for the Opsgenie heartbeat API?**
It does the same job, but the address and format are different, so existing Opsgenie pingers need repointing at their new webhook URL.

**What is running underneath?**
Three small Runbook Automation jobs: one that records each heartbeat, one that checks a heartbeat and talks to PagerDuty, and one that runs the check for everything each minute. See [The jobs](docs/jobs.md).

## For contributors

```bash
make test    # offline tests
make lint    # shellcheck and YAML checks
```

## Licence

MIT. See [LICENSE](LICENSE).
