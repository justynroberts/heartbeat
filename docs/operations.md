[PagerDuty Heartbeat Monitoring](../README.md) / Operations

# Operations

This is the page for after it's installed: changing what's monitored, keeping the volume sensible, and working out what's wrong when it misbehaves. If something is broken right now, skip to [Troubleshooting](#troubleshooting).

## Adding and removing heartbeats

To add one, run `scripts/install.sh` again with the full list of names, including the new one, and point the new pinger at the URL it prints. Keep any `name=window` settings in the list, because the installer rebuilds the sweep from what you give it. It always leaves the sweep switched off, so remember to switch it back on.

To remove one, take its step out of the Heartbeat Sweep job first, then delete its ping job and webhook. Do it in that order. If the ping job goes first, the sweep sees a heartbeat with no pings and opens an incident. If an incident is still open for it, resolve that by hand.

## Tuning one heartbeat

To change how long one heartbeat can be silent, put the window on the installer command line, for example `scripts/install.sh prod-eu-prometheus nightly-sync=15n`. [Choosing the window](setup.md#choosing-the-window) explains how to size it.

Anything else you want different goes on that heartbeat's step in the Heartbeat Sweep job. For a quieter severity on non-production, edit the step's arguments to `-heartbeat staging-prometheus -severity warning`.

The installer regenerates the sweep's steps each time it runs, so a hand edit like that severity has to be put back after a re-install.

## Planned maintenance

If you know something will be down, either disable the sweep schedule for the duration or take that heartbeat's step out of the sweep. A maintenance window on the PagerDuty service works as well and is usually less to remember to undo.

## Different teams, different services

One Check job sends everything to one PagerDuty service. If teams want their own alerts, install into one project per service.

## Volume

Every minute there's one sweep execution and one ping execution per heartbeat. The checks run inside the sweep and don't show up as executions of their own. With ten heartbeats that's about 16,000 executions a day, which is a lot to have cluttering a project you also use for real work.

So give it its own project and turn on execution history clean-up there (Project Settings, Edit Configuration, Execution History Clean). A day or two of history is plenty, since the check only ever looks at the last few minutes.

If that's still too much, run the sweep every two minutes or slow the heartbeats down, and widen the window to match.

## Who watches the watcher

If the sweep stops running, nothing alerts. It's the one gap in the design, and it's worth a failure notification on the Heartbeat Sweep job at the very least.

One thing that does work in your favour: a check that fails never sends a resolve. If either of its two reads fails, the job stops before it gets anywhere near PagerDuty.

## Credentials

The three keys live in Key Storage and reach the job as secure options.

Leave the jobs at INFO log level. At DEBUG, Runbook Automation can write secure option values into the execution log. We found this the hard way during testing. If a DEBUG run does happen, delete that execution and rotate the keys.

The token the check uses only needs to read executions, and the PagerDuty key only needs to read incidents. Don't reuse the install token for it.

Webhook URLs contain their own token. If one leaks, regenerate the webhook.

## Troubleshooting

To see what a check decided, open the Heartbeat Sweep execution for that minute. Each heartbeat's check prints the two API responses it read, and after each one the number it took from it:

```
{"recent_total":"0"}
{"open_total":"0"}
```

`recent_total` is how many heartbeats arrived inside the window. `open_total` is whether an incident is already open. If the check sent anything to PagerDuty, the response follows, ending in `"status": "success"`.

You'll also see two yellow warnings on every healthy check, `Step [3] did not run` and `Step [4] did not run`. Those are the trigger and resolve steps being skipped because there was nothing to send. They're normal.

| What you see | Usual cause | What to do |
| --- | --- | --- |
| Check fails at step 1 with `unauthorized` | The runtime token is missing, expired, or can't read executions | Replace `keys/project/<project>/rba-api-token` |
| Check fails at step 2 with 401 | Wrong PagerDuty key, or the wrong region URL | Replace `pd-api-key`. For EU, `pd_api_url` should be `https://api.eu.pagerduty.com` |
| The trigger step gets a 400 | Wrong routing key, or a US key sent to the EU endpoint | Replace `pd-routing-key` and check `events_url` |
| Every heartbeat alerts at once | The sweep was switched on before pings were flowing, or the pingers can't reach Runbook Automation | Run `heartbeat status <name>` for each, then fix the path |
| A heartbeat never alerts | The window says `m` (months) where it should say `n` (minutes) | Use `4n` |
| A window you set by hand has gone back to the default | The installer was re-run and rebuilt the sweep | Put the window on the installer command line, `name=26h` |
| Prometheus died and the incident took seven minutes, not five | Alertmanager keeps sending for a few minutes after Prometheus stops | Expected. See the [measured timeline](verification.md#a-real-prometheus-and-alertmanager) |
| A heartbeat alerts even though pings arrive | The ping job was renamed, so the check can't find it | It must be called exactly `heartbeat-ping-<name>` |
| Alertmanager heartbeats arrive every two minutes | `repeat_interval` is the same as `group_interval` | Set `repeat_interval: 30s`. See [Setup](setup.md#prometheus-and-alertmanager) |
| Alertmanager gets a 401 from the webhook | The webhook has an authorization string | Remove it. See [Setup](setup.md#prometheus-and-alertmanager) |
| A webhook returns 400, `Limit of running executions` | Two pings within about a second | Nothing. The first one counted |
| Import fails with `substeps must all be workflow steps` | A conditional step has been edited to `nodeStep: true` | The conditional and the HTTP steps inside it must both be `nodeStep: false` |
| Import fails on the conditional steps | You're on open source Rundeck | Conditional steps need Runbook Automation |
