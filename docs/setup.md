[PagerDuty Heartbeat Monitoring](../README.md) / Setup

# Setup

This takes you from nothing to a heartbeat that notifies someone through PagerDuty. It's about fifteen minutes of work, and nothing can alert until the last step, so stopping halfway is fine.

```mermaid
flowchart LR
    A["<b>1. Install</b><br/>run the installer"] --> B["<b>2. Send heartbeats</b><br/>Alertmanager or the<br/>heartbeat tool"]
    B --> C["<b>3. Switch on</b><br/>enable the schedule"]
    C --> D["<b>4. Try it</b><br/>stop one heartbeat<br/>and watch"]
```

## What to have ready

A Runbook Automation project to install into. Use a dedicated one if you can, because heartbeats generate a lot of executions (more on that in [Operations](operations.md#volume)).

Two Runbook Automation API tokens. One is for the installer and needs to import jobs, create webhooks and write to Key Storage. The other is the one the checks use every minute, and it only needs to read executions in the project. They can be the same token, but there's no reason to leave a powerful one sitting in Key Storage.

A PagerDuty REST API key. Read-only is enough; the check only uses it to look for an open incident.

The Events API v2 integration key from whichever PagerDuty service should receive the alerts.

## 1. Install

```bash
export RD_URL=https://your-instance.runbook.pagerduty.cloud   # no trailing slash
export RD_TOKEN=...
export RD_PROJECT=monitoring

export HEARTBEAT_RBA_TOKEN=...
export PD_API_KEY=...
export PD_ROUTING_KEY=...
# export PD_REGION=eu        # if your PagerDuty service is in the EU region
# export WEBHOOK_AUTH=1      # adds an authorization string to new webhooks; see below

scripts/install.sh prod-eu-prometheus prod-us-prometheus nightly-backup=26h
```

The arguments are the heartbeat names. Letters, digits, dots, dashes and underscores are allowed.

A name on its own alerts after four minutes of silence. Add `=<window>` to give one a different wait, as `nightly-backup=26h` does above. [Choosing the window](#choosing-the-window) covers what to put there.

The script stores the three keys under `keys/project/<project>/`, imports the jobs with your instance URL filled in, creates a webhook for each name and prints the webhook URLs. If you leave any of the key variables unset it skips that key, which is handy if you'd rather create those entries yourself.

It also turns the sweep's schedule off. You'll turn it back on in step 3.

You can run it again whenever you like. Jobs get updated in place and existing webhooks are left alone. Adding a heartbeat later is just running it again with a longer list.

## 2. Send heartbeats

### Prometheus and Alertmanager

Most Prometheus installs already have a `Watchdog` alert that fires permanently. Route it to the webhook:

```yaml
route:
  routes:
    - receiver: pd-heartbeat
      matchers:
        - alertname = "Watchdog"
      group_wait: 0s
      group_interval: 1m
      repeat_interval: 30s

receivers:
  - name: pd-heartbeat
    webhook_configs:
      - url: https://your-instance/api/46/webhook/<token>#heartbeat-prod-eu-prometheus
        send_resolved: false
```

There's a complete file in [examples/alertmanager.yml](../examples/alertmanager.yml).

Keep `repeat_interval` shorter than `group_interval`. An earlier version of this guide set both to one minute, and when we ran it against a real Alertmanager the heartbeats arrived every two minutes, not one. Alertmanager only re-sends on a `group_interval` tick, and only if `repeat_interval` has fully passed, so two equal values keep missing each other by a hair. With the values above we measured a heartbeat every 60 seconds.

Don't put an authorization string on a webhook that Alertmanager calls. We tried it. The webhook wants the string as the entire `Authorization` header, and Alertmanager always sends `Authorization: Bearer <something>`, which comes back as a 401. The long random token in the URL is the credential here, so treat the URL like a password.

One thing to expect: when Prometheus itself dies, Alertmanager keeps sending the last Watchdog for a few minutes before it gives up. In our test the incident opened about seven minutes after Prometheus stopped, not five. The [measured timeline](verification.md#a-real-prometheus-and-alertmanager) is on the verification page.

### Everything else

Use the [command-line tool](cli.md), or just call the webhook:

```bash
curl -X POST -H 'Content-Type: application/json' -d '{}' "https://your-instance/api/46/webhook/<token>"
```

These callers can use an authorization string. Install with `WEBHOOK_AUTH=1` and send it as the whole header value, `Authorization: <string>`, with no `Bearer` in front.

## 3. Switch it on

First make sure the heartbeats are actually arriving:

```bash
bin/heartbeat status prod-eu-prometheus
# prod-eu-prometheus: healthy (3 ping(s) inside 4n, last 2026-11-28T10:11:34Z)
```

When they all say healthy, enable the schedule on the Heartbeat Sweep job. The installer prints the API call for it, or you can flip the schedule toggle on the job in the UI.

If you switch it on before pings are flowing, every heartbeat will alert within a few minutes. That's the system doing its job, but it's a bad way to introduce it to your on-call.

## 4. Try it out

Stop one pinger, or disable its webhook, and wait about five minutes. You should get exactly one incident titled `Heartbeat missed: <name>`.

Acknowledge it and wait another minute or two. Nothing new should turn up.

Then put the pinger back. The incident should resolve within a minute without you touching it.

## Choosing the window

The window is how long a heartbeat can stay silent before you're told. Each check looks back that far, and if nothing arrived in that time it opens an incident.

![Two timelines. In the first, one heartbeat is missing inside the four-minute window but others arrived, so nothing happens. In the second, nothing arrived for the whole window, so an incident opens.](images/window.svg)

The default is four minutes, written `4n`. Since the check runs once a minute, you hear about a silent heartbeat roughly five minutes after its last signal.

Give the window the heartbeat's interval plus two or three spare intervals, so a single late ping doesn't notify anyone.

| The heartbeat arrives | A sensible window | You're told after about |
| --- | --- | --- |
| Every minute | `4n` (the default) | 5 minutes |
| Every 5 minutes | `15n` | 16 minutes |
| Every hour | `3h` | 3 hours |
| Once a day | `26h` | 26 hours |

The units are `n` for minutes, `h` for hours, `d` for days and `w` for weeks. Minutes are `n`, not `m`: in Runbook Automation `m` means months, so `4m` would quietly never alert. This one caught us out, and the installer now refuses it.

### Changing it

The easy way is on the installer command line. Run it again with the full list of names and the window you want:

```bash
scripts/install.sh prod-eu-prometheus nightly-backup=26h queue-export=15n
```

That rewrites the Heartbeat Sweep job, which holds one step per heartbeat, and leaves everything else alone. The schedule is switched off by the run, so turn it back on afterwards.

To change it in the UI, open the Heartbeat Sweep job, edit the step for that heartbeat and add `-recent_filter 26h` to its arguments. Bear in mind the installer regenerates those steps, so a later run will drop anything you added by hand. If you use the installer at all, keep the windows on its command line.

To change the default for every heartbeat that doesn't have its own, edit the `recent_filter` option on the Heartbeat Check job.

## Using Terraform

If you manage Runbook Automation with Terraform, there's a [sample configuration](../examples/terraform/) that creates the same jobs, webhooks and keys as the installer, with the heartbeats and their windows as a map. It has been applied and destroyed against SaaS.

## Doing it by hand

If you'd rather import through the UI, generate the job files first. This doesn't touch the API:

```bash
scripts/install.sh --render-only build prod-eu-prometheus nightly-backup=26h
```

(The files in `jobs/` are the same thing for three example names.)

Then:

1. In `heartbeat-check.yaml`, replace the `CHANGE-ME` base URL. If your project isn't called `heartbeat`, fix the Key Storage paths too, and for an EU service region change the two PagerDuty URLs.
2. Create three password entries in Key Storage: `keys/project/<project>/rba-api-token`, `pd-api-key` and `pd-routing-key`.
3. Import the three files into the project with Jobs, Upload Definition.
4. Create a webhook for each heartbeat using the Run Job handler, pointed at that heartbeat's ping job. It needs no payload mapping.
5. Turn the sweep's schedule off until pings are flowing.
