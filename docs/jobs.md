[PagerDuty Heartbeat Monitoring](../README.md) / The jobs

# The jobs

You don't need to read this to use Heartbeat Monitoring. It's here for when you want to know what is actually running in your Runbook Automation project, or need to explain it to someone.

There are three kinds of job. The two diagrams below show how they connect and what the check decides.

## How they connect

```mermaid
flowchart TD
    subgraph pingers[Your pingers]
        AM[Alertmanager Watchdog]
        CLI[heartbeat CLI or cron job]
    end

    AM -->|POST every minute| WH[Webhook, one per heartbeat]
    CLI -->|POST| WH
    WH --> PING["heartbeat-ping-&lt;name&gt;<br/>does nothing; each run is one ping"]
    PING --> HIST[(Execution history)]

    SCHED([Schedule, every minute]) --> SWEEP[Heartbeat Sweep]
    SWEEP -->|job reference per heartbeat| CHECK[Heartbeat Check]

    CHECK -->|1. count recent pings| HIST
    CHECK -->|2. count open incidents| PDREST[PagerDuty REST API]
    CHECK -->|3. trigger or resolve, only on a change| PDEV[PagerDuty Events API]
    PDEV --> INC[Incident on your service]
```

The checks run inside the sweep's own execution, one after another, so in the activity list you'll see one Heartbeat Sweep a minute, not a separate entry per check.

The two halves never call each other. All they share is the ping job's execution history: one side writes to it by running, the other reads it.

## What Heartbeat Check decides

```mermaid
flowchart TD
    START([Heartbeat Check runs for one heartbeat]) --> S1[Step 1: count successful runs of<br/>heartbeat-ping-&lt;name&gt; inside the window]
    S1 -->|API call fails| FAIL([Job fails, no event sent])
    S1 --> S2[Step 2: count open or acknowledged incidents<br/>with key heartbeat-&lt;name&gt;]
    S2 -->|API call fails| FAIL
    S2 --> Q1{Recent pings?}

    Q1 -->|None| Q2{Incident open?}
    Q1 -->|Some| Q3{Incident open?}

    Q2 -->|No| TRIGGER[Step 3: send trigger<br/>dedup key heartbeat-&lt;name&gt;]
    Q2 -->|Yes| QUIET1([Nothing: already alerting])

    Q3 -->|Yes| RESOLVE[Step 4: send resolve<br/>same dedup key]
    Q3 -->|No| QUIET2([Nothing: healthy])

    TRIGGER --> DONE([Done])
    RESOLVE --> DONE
```

Nearly every run ends in one of the two "Nothing" boxes, having made two reads and sent no events.

## Job reference

| Job | How many | Started by | Steps |
| --- | --- | --- | --- |
| `heartbeat-ping-<name>` | One per heartbeat | Its webhook | One data step that does nothing. The name must stay exact, because the check finds it by name |
| `Heartbeat Check` | One | A job reference from the sweep, the CLI, or by hand | Two HTTP reads, then two conditional HTTP posts |
| `Heartbeat Sweep` | One | Schedule, every minute | One job reference per heartbeat. A failure for one heartbeat does not stop the others |

Each heartbeat has its own ping job because the executions API can filter by job name but not by option value. Separate jobs are the only way to give each heartbeat its own history.

### Heartbeat Check options

| Option | Default | Meaning |
| --- | --- | --- |
| `heartbeat` | required | The heartbeat name. Matches the ping job suffix and the dedup key |
| `recent_filter` | `4n` | How far back a ping counts. `n` is minutes. See [Choosing the window](setup.md#choosing-the-window) |
| `severity` | `critical` | Severity on the trigger event: `critical`, `error`, `warning` or `info` |
| `rba_base_url`, `rba_api_version` | set at install | Where to read ping history |
| `pd_api_url`, `events_url` | US endpoints | Change for a PagerDuty EU service region |
| `rba_token`, `pd_api_key`, `routing_key` | from Key Storage | Never typed in |

The sweep passes `heartbeat`, plus `recent_filter` for any heartbeat installed with its own window (`name=26h`). To override anything else for one heartbeat, add it to that heartbeat's step, for example `-heartbeat staging-prometheus -severity warning`.
