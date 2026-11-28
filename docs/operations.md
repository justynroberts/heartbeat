# Operations

Everyday tasks once heartbeats are running, and what to check when something looks wrong. If you are in a hurry, go straight to [Troubleshooting](#troubleshooting).

## Day to day

| Task | How |
| --- | --- |
| Add a heartbeat | Re-run `scripts/install.sh` with the full list of names including the new one, then point the pinger at the new webhook URL. The installer switches the sweep off, so switch it back on afterwards |
| Remove a heartbeat | Delete its step from Heartbeat Sweep first, then its ping job and webhook. Resolve any open incident by hand |
| Change severity | Add `-severity warning` to that heartbeat's step in the sweep. Use `warning` for non-production |
| Change the window | Add `-recent_filter 15n` to that heartbeat's step. See [Choosing the window](setup.md#choosing-the-window) |
| Planned maintenance | Disable the sweep schedule, or remove that heartbeat's sweep step, for the duration. A PagerDuty maintenance window on the service also works |
| Route to different teams | One Check job alerts into one service. For per-team services, install into one project per service |

## Volume

Each minute runs one sweep, one check per heartbeat and one ping per heartbeat. Ten heartbeats is about 30,000 executions a day.

- Use a **dedicated project** and turn on execution history clean-up for it (Project Settings, Edit Configuration, Execution History Clean). Keeping one or two days is plenty; only the last few minutes of ping history are ever read.
- To halve the volume, run the sweep every two minutes or raise the Alertmanager `repeat_interval`, and widen the window to match.

## Watching the watchdog

If the sweep itself stops running, nothing alerts. Two cheap guards:

- Add a failure notification to the Heartbeat Sweep job.
- Check the sweep from outside on a slow timer, for example a PagerDuty-side check that an expected daily event arrived.

A failed check never sends a resolve. If either read fails, the job stops before the trigger and resolve steps.

## Credentials

- The three keys live in Key Storage and reach the job through secure options.
- **Keep the jobs at INFO log level.** Runs at DEBUG can write secure option values into the execution log. If a DEBUG run happens, delete that execution and rotate the keys.
- The runtime Runbook Automation token only needs to read executions in the project. The PagerDuty REST key only needs read access. Do not reuse the install token.
- A webhook URL contains its own token. Treat URLs as secrets and regenerate the webhook if one leaks.

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Check fails at step 1 with `unauthorized` | Runtime token missing, expired, or not allowed to read executions | Replace `keys/project/<project>/rba-api-token` |
| Check fails at step 2 with 401 | PagerDuty REST key wrong, or wrong region URL | Replace `pd-api-key`; for EU set `pd_api_url` to `https://api.eu.pagerduty.com` |
| Trigger step returns 400 | Routing key wrong, or US key sent to the EU endpoint | Replace `pd-routing-key`; check `events_url` |
| Every heartbeat alerts at once | Sweep switched on before pings were flowing, or Runbook Automation was unreachable from the pingers | `heartbeat status <name>` for each, then fix the pinger path |
| Heartbeat never alerts | Window uses `m` (months) instead of `n` (minutes) | Use `4n` |
| Heartbeat alerts although pings arrive | Ping job renamed, so the check cannot find it | The job must be named exactly `heartbeat-ping-<name>` |
| Alertmanager gets HTTP 401 from the webhook | The webhook has an authorization string | Remove it; see [Setup](setup.md#prometheus-and-alertmanager) |
| Webhook returns 400 `Limit of running executions` | Two pings within about a second | Harmless. The first ping counted |
| Import fails: `substeps must all be workflow steps` | An edited conditional step has `nodeStep: true` | Conditional steps and their HTTP sub-steps must both be `nodeStep: false` |
| Import fails on the conditional steps | Open source Rundeck | Conditional steps need Runbook Automation |

To see what a check decided, open its execution. At INFO it logs the two counts it read:

```
{"recent_total":"0"}
{"open_total":"0"}
```

followed by the PagerDuty response if it sent an event.
