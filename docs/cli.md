[PagerDuty Heartbeat Monitoring](../README.md) / Command-line tool

# The heartbeat command-line tool

Prometheus can send its own heartbeats through Alertmanager. Most other things can't, which is what this is for: backups, cron jobs, data syncs, containers. It's one bash script, `bin/heartbeat`, and all it needs is curl.

Put it somewhere on your `PATH`:

```bash
install -m 755 bin/heartbeat /usr/local/bin/heartbeat
```

## Telling it where to send

Each heartbeat has its own webhook, so the tool needs to know which URL goes with which name. List them in `~/.config/heartbeat/config`, one per line, with the authorization string on the end if the webhook has one:

```
# name            webhook url                                           authorization string
nightly-backup    https://your-instance/api/46/webhook/AbC123...        Xy7...
queue-worker      https://your-instance/api/46/webhook/DeF456...
```

That file holds credentials, so `chmod 600` it.

If you only have one heartbeat, in a container for instance, skip the file and set `HEARTBEAT_WEBHOOK_URL` (and `HEARTBEAT_WEBHOOK_SECRET` if needed).

## Sending

```bash
heartbeat ping nightly-backup
```

That sends one heartbeat and exits 0 if it was accepted.

Occasionally you'll see `ping already in flight`. It means another ping for the same name landed a moment earlier and is still being recorded. That earlier one counts, so this is treated as success.

The command you'll probably use most is `exec`:

```bash
heartbeat exec nightly-backup -- /opt/backup/run.sh --full
```

It runs your command and sends a heartbeat only if the command exits 0. A failed backup sends nothing, the heartbeat goes quiet, and you get notified.

```mermaid
flowchart LR
    A[heartbeat exec<br/>runs your command] --> B{Did it<br/>succeed?}
    B -->|Yes| C[Heartbeat sent]
    B -->|No| D[Nothing sent]
    D --> E[Window passes,<br/>PagerDuty incident opens]
```

The exit code is always your command's own. Wrapping a job never changes whether cron sees it as failed. If the job works but the ping can't be sent, you get a warning on stderr and exit 0, because the backup did succeed.

In a crontab:

```
0 2 * * *  heartbeat exec nightly-backup -- /opt/backup/run.sh
```

A daily job needs a much longer window than the default four minutes. Install it as `nightly-backup=26h`, and see [Choosing the window](setup.md#choosing-the-window) for other intervals.

## Checking

These two talk to the API, so they need a bit more:

```bash
export RD_URL=https://your-instance.runbook.pagerduty.cloud
export RD_TOKEN=...          # needs to read executions, and run jobs for `check`
export RD_PROJECT=monitoring
```

`status` tells you whether pings have arrived inside the window:

```bash
$ heartbeat status nightly-backup
nightly-backup: healthy (1 ping(s) inside 4n, last 2026-11-28T02:00:41Z)

$ heartbeat status queue-worker
queue-worker: MISSED (no ping inside 4n, last 2026-11-28T09:12:03Z)
```

It exits 0 for healthy, 1 for missed and 2 if something went wrong talking to the API, so it's safe to use in scripts. If a heartbeat is checked with a different window, set `HEARTBEAT_WINDOW` to match, for example `HEARTBEAT_WINDOW=26h`.

`check` runs the Heartbeat Check job for one heartbeat straight away:

```bash
$ heartbeat check queue-worker
check started for queue-worker: https://your-instance/project/monitoring/execution/show/70687
```

That's useful when you've just fixed something and don't want to wait for the next sweep to clear the incident.

## Settings

| Variable | Default | What it does |
| --- | --- | --- |
| `HEARTBEAT_CONFIG` | `~/.config/heartbeat/config` | Where the config file lives |
| `HEARTBEAT_WEBHOOK_URL` | | Webhook URL; wins over the config file |
| `HEARTBEAT_WEBHOOK_SECRET` | | Authorization string to go with it |
| `RD_URL`, `RD_TOKEN`, `RD_PROJECT` | | API access for `status` and `check` |
| `HEARTBEAT_WINDOW` | `4n` | Window `status` looks at (`n` is minutes) |
| `HEARTBEAT_API_VERSION` | `46` | API version used in request paths |
