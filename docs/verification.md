[PagerDuty Heartbeat Monitoring](../README.md) / Verification

# Verification

We've run this end to end twice: on a self-hosted instance on 28 November 2026, and on Runbook Automation SaaS with a real Prometheus and Alertmanager on 1 December 2026. This page says what was tested, what broke along the way, and what we haven't tried, so you can decide how much of your own testing to do.

## First run: self-hosted

Runbook Automation 6.3.0 (build 20261022), self-hosted, reporting API v60. The jobs call API v46 paths.

PagerDuty in the US region, with a temporary low-urgency service and an Events API v2 integration.

Three heartbeats: `prod-eu-prometheus`, `prod-us-prometheus` and `staging-prometheus`. Pings were sent to the webhooks with curl and with the command-line tool. There was no real Alertmanager involved.

## What we ran

| # | Scenario | Result |
| --- | --- | --- |
| 1 | Import all the jobs | Passed, once the fixes below were in |
| 2 | Ping through a webhook | The ping job ran and succeeded |
| 3 | Healthy: pings arriving, no incident | Two reads, no events sent |
| 4 | Pings stop for longer than the window | One incident opened |
| 5 | Check again while the incident is open | No second event |
| 6 | Acknowledge the incident, pings still missing | Nobody notified again |
| 7 | Pings resume | Resolved by the next scheduled sweep |
| 8 | Scheduled sweep across three heartbeats | Each checked, keys read from Key Storage |
| 9 | Window units | `4n` returned nothing once the last ping was over four minutes old. `4m` still returned results |
| 10 | Webhook authorization string | Raw header accepted. No header got a 400, `Bearer <string>` got a 401 |
| 11 | Run the installer twice | The second run changed nothing |
| 12 | `ping`, `exec`, `status` and `check` from the command line | All worked against the live instance |

The outage in rows 4 to 7 used two PagerDuty events in total.

## Second run: Runbook Automation SaaS

The whole design leans on HTTP and data steps running server-side, so the question for SaaS was whether it works with no runner and no local script execution. It does.

This run was on Runbook Automation 6.4 (build 20261118, API v61) with a new project, two heartbeats and the same temporary PagerDuty service. Nothing in the project used a runner.

| # | Scenario | Result |
| --- | --- | --- |
| 1 | Install into an empty project with `scripts/install.sh` | Keys, jobs and webhooks created, sweep left off |
| 2 | `status` before any ping | `MISSED`, exit 1 |
| 3 | `ping`, and `exec` with a passing command | Heartbeat sent, exit 0 |
| 4 | `exec` with a failing command | Nothing sent, exit 1 |
| 5 | Check while healthy | Two reads, no events sent |
| 6 | One heartbeat goes quiet, the other keeps pinging | One incident, 4 minutes 53 seconds after the last ping. The other never alerted |
| 7 | Four sweeps while the incident is open, then acknowledged | No further events |
| 8 | Heartbeat returns | Resolved 17 seconds later, by the next sweep |
| 9 | Sweep after the resolve | No event |
| 10 | Re-install with `demo-backup=26h` | Sweep step carries `-recent_filter 26h` |

All the executions in the project succeeded. The incident's own log shows one trigger, one acknowledge and one resolve.

The acknowledge in row 7 was sent through the Events API, not clicked by a person in PagerDuty.

### Terraform

The [Terraform sample](../examples/terraform/) was applied to a second empty project on the same instance, with provider 1.5.0. A repeat plan showed no changes, an outage and recovery behaved as in rows 6 and 8, and `terraform destroy` left nothing behind.

### A real Prometheus and Alertmanager

For the same run we put Prometheus 3.16.0 and Alertmanager 0.35.1 in front of one webhook, with a `Watchdog` rule and the route from [examples/alertmanager.yml](../examples/alertmanager.yml). Then we stopped Prometheus.

![Timeline of the test. Prometheus stopped at 11:51:02. Alertmanager kept sending heartbeats until 11:53:38. The incident opened at 11:58:01. Prometheus was restarted at 11:58:20 and the incident resolved at 11:59:01.](images/alertmanager-outage.svg)

| When (UTC) | What happened |
| --- | --- |
| 11:51:02 | Prometheus stopped |
| 11:53:38 | Last heartbeat from Alertmanager |
| 11:58:01 | Incident opened, 6 minutes 59 seconds after Prometheus stopped |
| 11:58:20 | Prometheus restarted |
| 11:58:32 | First heartbeat after the restart |
| 11:59:01 | Incident resolved, 41 seconds after the restart |

Two things came out of it.

The example route was wrong. It set `group_interval` and `repeat_interval` both to one minute, and Alertmanager sent a heartbeat every two minutes: three in a row, exactly 120 seconds apart. With `repeat_interval: 30s` we measured four gaps of exactly 60 seconds. The example and the setup guide now use that.

A dead Prometheus takes longer to notice than a dead cron job. Alertmanager kept sending the Watchdog for about two and a half minutes after Prometheus stopped, so the four-minute window started late. Plan on roughly seven minutes for a Prometheus outage with the defaults.

## What broke

The first version of these jobs was written from the documentation and had never been run. Five things in it were wrong.

The conditional steps wouldn't import. They were marked `nodeStep: true` but contained workflow HTTP steps, and the two have to match. Both are `nodeStep: false` now.

The secure options came through empty. With `valueExposed: false`, a secure option isn't expanded into step configuration, so the first API call went out with no token. The three key options are now `valueExposed: true`.

Healthy runs sent a resolve event. This was the nasty one. The JSON mapper names captured values after the keys in its filter and ignores the prefix, so both counts were captured as `data.total` and the second overwrote the first. The conditions ended up comparing text that had never been filled in. The counts are now `data.recent_total` and `data.open_total`.

The debug step leaked credentials. It dumped every variable at DEBUG level, including the secure options, in clear text. We removed it. The counts are logged at INFO anyway.

Alertmanager can't use a webhook authorization string (row 10 of the first run). The setup guide now says to rely on the token in the URL.

The second run added a sixth: the Alertmanager route in the examples pinged at half the rate it claimed, as described above.

## Not tested yet

PagerDuty's EU endpoints.

Resolving an incident by hand while pings are still missing. We didn't run it as its own case, though it puts the system in the same state as row 4.

Sustained volume: ten heartbeats for a day, say, with execution clean-up running.

Alertmanager dying, or losing its route to Runbook Automation, as opposed to Prometheus dying. It should behave like any other heartbeat that stops, with no extra delay, but we didn't run it.

Acknowledging from the PagerDuty app. Both runs acknowledged through an API.

## Doing it yourself

`make test` covers the command-line tool and the installer's rendering without needing an instance. For a live run, install into a scratch project with a throwaway PagerDuty service and follow [Try it out](setup.md#4-try-it-out).
