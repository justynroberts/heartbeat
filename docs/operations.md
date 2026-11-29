# Operations

This is the page for after it's installed: changing what's monitored, keeping the volume sensible, and working out what's wrong when it misbehaves. If something is broken right now, skip to [Troubleshooting](#troubleshooting).

## Adding and removing heartbeats

To add one, run `scripts/install.sh` again with the full list of names, including the new one, and point the new pinger at the URL it prints. The installer always leaves the sweep switched off, so remember to switch it back on.

To remove one, take its step out of the Heartbeat Sweep job first, then delete its ping job and webhook. Do it in that order. If the ping job goes first, the sweep sees a heartbeat with no pings and pages someone. If an incident is still open for it, resolve that by hand.

## Tuning one heartbeat

The sweep only passes the heartbeat's name to the check. Anything else you want different goes on that heartbeat's step in the sweep.

For a quieter severity on non-production: `-heartbeat staging-prometheus -severity warning`.

For a longer window: `-heartbeat nightly-sync -recent_filter 15n`. [Choosing the window](setup.md#choosing-the-window) explains how to size it.

## Planned maintenance

If you know something will be down, either disable the sweep schedule for the duration or take that heartbeat's step out of the sweep. A maintenance window on the PagerDuty service works as well and is usually less to remember to undo.

## Different teams, different services

One Check job sends everything to one PagerDuty service. If teams want their own alerts, install into one project per service.

## Volume

Every minute there's one sweep run, one check per heartbeat and one ping per heartbeat. With ten heartbeats that's about 30,000 executions a day, which is a lot to have cluttering a project you also use for real work.

So give it its own project and turn on execution history clean-up there (Project Settings, Edit Configuration, Execution History Clean). A day or two of history is plenty, since the check only ever looks at the last few minutes.

If that's still too much, run the sweep every two minutes or raise the Alertmanager `repeat_interval`, and widen the window to match.

## Who watches the watcher

If the sweep stops running, nothing alerts. It's the one gap in the design, and it's worth a failure notification on the Heartbeat Sweep job at the very least.

One thing that does work in your favour: a check that fails never sends a resolve. If either of its two reads fails, the job stops before it gets anywhere near PagerDuty.

## Credentials

The three keys live in Key Storage and reach the job as secure options.

Leave the jobs at INFO log level. At DEBUG, Runbook Automation can write secure option values into the execution log. We found this the hard way during testing. If a DEBUG run does happen, delete that execution and rotate the keys.

The token the check uses only needs to read executions, and the PagerDuty key only needs to read incidents. Don't reuse the install token for it.

Webhook URLs contain their own token. If one leaks, regenerate the webhook.

## Troubleshooting

To see what a check decided, open its execution. At INFO it logs the two numbers it read, then the PagerDuty response if it sent anything:

```
{"recent_total":"0"}
{"open_total":"0"}
```

| What you see | Usual cause | What to do |
| --- | --- | --- |
| Check fails at step 1 with `unauthorized` | The runtime token is missing, expired, or can't read executions | Replace `keys/project/<project>/rba-api-token` |
| Check fails at step 2 with 401 | Wrong PagerDuty key, or the wrong region URL | Replace `pd-api-key`. For EU, `pd_api_url` should be `https://api.eu.pagerduty.com` |
| The trigger step gets a 400 | Wrong routing key, or a US key sent to the EU endpoint | Replace `pd-routing-key` and check `events_url` |
| Every heartbeat alerts at once | The sweep was switched on before pings were flowing, or the pingers can't reach Runbook Automation | Run `heartbeat status <name>` for each, then fix the path |
| A heartbeat never alerts | The window says `m` (months) where it should say `n` (minutes) | Use `4n` |
| A heartbeat alerts even though pings arrive | The ping job was renamed, so the check can't find it | It must be called exactly `heartbeat-ping-<name>` |
| Alertmanager gets a 401 from the webhook | The webhook has an authorization string | Remove it. See [Setup](setup.md#prometheus-and-alertmanager) |
| A webhook returns 400, `Limit of running executions` | Two pings within about a second | Nothing. The first one counted |
| Import fails with `substeps must all be workflow steps` | A conditional step has been edited to `nodeStep: true` | The conditional and the HTTP steps inside it must both be `nodeStep: false` |
| Import fails on the conditional steps | You're on open source Rundeck | Conditional steps need Runbook Automation |
