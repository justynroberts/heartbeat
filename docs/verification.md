# Verification

What has been proven to work, on what, and what has not been tried yet, so you can judge how much testing to do yourself.

End-to-end test run on 28 November 2026.

## Environment

- Runbook Automation 6.3.0 (build 20261022), self-hosted, API v60. Requests used API v46 paths.
- PagerDuty US service region, a temporary low-urgency service with an Events API v2 integration.
- Three heartbeats: `prod-eu-prometheus`, `prod-us-prometheus`, `staging-prometheus`.
- Pings were sent to the webhooks with curl and the CLI. No Alertmanager was in the loop.

## Results

| # | Scenario | Expected | Result |
| --- | --- | --- | --- |
| 1 | Import all jobs | All import | Pass, after the fixes below |
| 2 | Ping through the webhook | Ping job runs and succeeds | Pass |
| 3 | Healthy: pings present, no incident | Two reads, no events | Pass |
| 4 | Pings stop for longer than the window | One trigger | Pass, one incident |
| 5 | Check again while the incident is open | No second event | Pass |
| 6 | Incident acknowledged, pings still missing | No re-page | Pass |
| 7 | Pings resume | Resolve | Pass, resolved by the next scheduled sweep |
| 8 | Scheduled sweep, three heartbeats through job references | Each checked with keys from Key Storage | Pass |
| 9 | Window units | `4n` is four minutes | Pass. `4n` returned 0 once the last ping was over four minutes old; `4m` still returned 2 |
| 10 | Webhook authorization string | Raw header accepted | Pass. No header: 400. `Bearer <string>`: 401 |
| 11 | Installer, run twice | Second run changes nothing | Pass |
| 12 | CLI `ping`, `exec`, `status`, `check` | Work against the live instance | Pass |

The whole outage in rows 4 to 7 cost two PagerDuty events.

## Runbook Automation SaaS

The design depends on the HTTP and data steps running server-side. That is confirmed on Runbook Automation SaaS: the jobs run with no runner and no local script execution. The scenario table above is from the self-hosted run; the SaaS confirmation was made separately.

## What the test changed in the original design

Five things in the first draft did not survive contact with a real instance.

1. **Conditional steps would not import.** They were `nodeStep: true` with workflow HTTP steps inside. The parent and its sub-steps must be the same kind, so the conditionals are now `nodeStep: false`.
2. **Secure options were empty.** With `valueExposed: false` a secure option is not expanded into step configuration, so the first API call went out with no token. The three key options are now `valueExposed: true`.
3. **Healthy runs sent a resolve.** The JSON mapper names captured values after the keys in the filter and ignores the prefix, so both counts were captured as `data.total` and the second overwrote the first. The conditions then compared unresolved text. The counts are now captured as `data.recent_total` and `data.open_total`.
4. **The debug step leaked credentials.** The variable dump printed secure option values in clear text at DEBUG level. It has been removed; the counts are logged at INFO anyway.
5. **Alertmanager cannot use a webhook authorization string.** See row 10. The setup guide now says to rely on the URL token for Alertmanager.

## Not tested

- **A real Alertmanager** sending the Watchdog. The route in the setup guide follows the Alertmanager documentation but was not exercised.
- **PagerDuty EU endpoints.**
- **Manual resolve while pings are missing.** Not run separately; it is the same state as row 4 (no pings, nothing open).
- **Sustained volume**, for example ten heartbeats for a day, and execution clean-up under that load.

## Repeating it

The offline tests (`make test`) cover the CLI and the installer's rendering. For a live run, install into a scratch project with a throwaway PagerDuty service and walk through [Test it](setup.md#test-it).
