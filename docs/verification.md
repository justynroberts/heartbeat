# Verification

We ran this end to end against a real instance on 28 November 2026. This page says what was tested, what broke along the way, and what we haven't tried, so you can decide how much of your own testing to do.

## The setup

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
| 6 | Acknowledge the incident, pings still missing | Nobody re-paged |
| 7 | Pings resume | Resolved by the next scheduled sweep |
| 8 | Scheduled sweep across three heartbeats | Each checked, keys read from Key Storage |
| 9 | Window units | `4n` returned nothing once the last ping was over four minutes old. `4m` still returned results |
| 10 | Webhook authorization string | Raw header accepted. No header got a 400, `Bearer <string>` got a 401 |
| 11 | Run the installer twice | The second run changed nothing |
| 12 | `ping`, `exec`, `status` and `check` from the command line | All worked against the live instance |

The outage in rows 4 to 7 used two PagerDuty events in total.

## Runbook Automation SaaS

The whole design leans on HTTP and data steps running server-side. That has been confirmed on Runbook Automation SaaS, with no runner and no local script execution. It was confirmed separately from the run above, which was on self-hosted.

## What broke

The first version of these jobs was written from the documentation and had never been run. Five things in it were wrong.

The conditional steps wouldn't import. They were marked `nodeStep: true` but contained workflow HTTP steps, and the two have to match. Both are `nodeStep: false` now.

The secure options came through empty. With `valueExposed: false`, a secure option isn't expanded into step configuration, so the first API call went out with no token. The three key options are now `valueExposed: true`.

Healthy runs sent a resolve event. This was the nasty one. The JSON mapper names captured values after the keys in its filter and ignores the prefix, so both counts were captured as `data.total` and the second overwrote the first. The conditions ended up comparing text that had never been filled in. The counts are now `data.recent_total` and `data.open_total`.

The debug step leaked credentials. It dumped every variable at DEBUG level, including the secure options, in clear text. We removed it. The counts are logged at INFO anyway.

Alertmanager can't use a webhook authorization string (row 10). The setup guide now says to rely on the token in the URL.

## Not tested yet

A real Alertmanager sending the Watchdog. The route in the setup guide follows the Alertmanager documentation, but nothing exercised it.

PagerDuty's EU endpoints.

Resolving an incident by hand while pings are still missing. We didn't run it as its own case, though it puts the system in the same state as row 4.

Sustained volume: ten heartbeats for a day, say, with execution clean-up running.

## Doing it yourself

`make test` covers the command-line tool and the installer's rendering without needing an instance. For a live run, install into a scratch project with a throwaway PagerDuty service and follow [Trying it out](setup.md#trying-it-out).
