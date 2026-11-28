# The heartbeat CLI

Use this when the thing you want to watch is not Prometheus: a backup, a cron job, a data sync, a container. One short command sends a heartbeat, and another tells you whether heartbeats are arriving.

`bin/heartbeat` is a single file that needs only bash and curl.

Copy it somewhere on your `PATH`:

```bash
install -m 755 bin/heartbeat /usr/local/bin/heartbeat
```

## Sending heartbeats

Tell it where each heartbeat's webhook is, in `~/.config/heartbeat/config`. One line per heartbeat: name, webhook URL, and the authorization string if the webhook has one.

```
# name            webhook url                                           authorization string
nightly-backup    https://your-instance/api/46/webhook/AbC123...        Xy7...
queue-worker      https://your-instance/api/46/webhook/DeF456...
```

The file holds credentials, so keep it private: `chmod 600 ~/.config/heartbeat/config`.

For a single heartbeat, for example in a container, environment variables work instead: `HEARTBEAT_WEBHOOK_URL` and optionally `HEARTBEAT_WEBHOOK_SECRET`.

### ping

```bash
heartbeat ping nightly-backup
```

Exits 0 when the ping was accepted. If a ping sent a moment earlier is still being recorded, it reports `ping already in flight`, which also exits 0, because that earlier ping counts.

### exec

```bash
heartbeat exec nightly-backup -- /opt/backup/run.sh --full
```

Runs the command and pings only if it exits 0. The exit code is always the command's own, so wrapping a job never changes whether cron or your scheduler sees it as failed. If the job succeeds but the ping cannot be sent, you get a warning on stderr and exit 0.

In a crontab:

```
0 2 * * *  heartbeat exec nightly-backup -- /opt/backup/run.sh
```

A job that runs daily needs a longer window than the default. See [Choosing the window](setup.md#choosing-the-window).

## Checking on heartbeats

These two commands use the API, so they need:

```bash
export RD_URL=https://your-instance.runbook.pagerduty.cloud
export RD_TOKEN=...          # read executions; run jobs, for `check`
export RD_PROJECT=monitoring
```

### status

```bash
$ heartbeat status nightly-backup
nightly-backup: healthy (1 ping(s) inside 4n, last 2026-11-28T02:00:41Z)

$ heartbeat status queue-worker
queue-worker: MISSED (no ping inside 4n, last 2026-11-28T09:12:03Z)
```

Exit code 0 when healthy, 1 when missed, 2 on a usage or connection error. Set `HEARTBEAT_WINDOW` to match the window that heartbeat is checked with, for example `HEARTBEAT_WINDOW=26h`.

### check

```bash
$ heartbeat check queue-worker
check started for queue-worker: https://your-instance/project/monitoring/execution/show/70687
```

Runs Heartbeat Check for one heartbeat now, without waiting for the next sweep. Useful right after fixing something.

## Settings

| Variable | Default | Purpose |
| --- | --- | --- |
| `HEARTBEAT_CONFIG` | `~/.config/heartbeat/config` | Config file location |
| `HEARTBEAT_WEBHOOK_URL` | | Webhook URL, overrides the config file |
| `HEARTBEAT_WEBHOOK_SECRET` | | Authorization string to go with it |
| `RD_URL`, `RD_TOKEN`, `RD_PROJECT` | | API access for `status` and `check` |
| `HEARTBEAT_WINDOW` | `4n` | Window used by `status` (`n` is minutes) |
| `HEARTBEAT_API_VERSION` | `46` | API version in request paths |
