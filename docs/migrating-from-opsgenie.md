[PagerDuty Heartbeat Monitoring](../README.md) / Migrating from Opsgenie

# Migrating from Opsgenie heartbeats

If you use Opsgenie heartbeats today, this page takes you across to PagerDuty Heartbeat Monitoring one heartbeat at a time. You can run both side by side until you're happy, so there's no moment where nothing is watching.

The idea is the same in both products. A system pings on a timer, and you're alerted when the pings stop for longer than you've allowed. What changes is where the pings go and how each heartbeat is created.

## What carries over and what changes

| | In Opsgenie | In PagerDuty Heartbeat Monitoring |
| --- | --- | --- |
| A heartbeat | Has a name and an interval | Has a name and a window. The meaning is the same: alert if nothing arrives for this long |
| Where pings go | One API address, with the heartbeat name in the path and an API key in a header | One webhook URL per heartbeat. The URL itself is the credential |
| Who gets alerted | The team set on the heartbeat | Whoever is on call for the PagerDuty service you install against |
| Creating one | In the UI or through the API | One installer command, or [Terraform](../examples/terraform/) |

Two differences are worth planning for.

Every pinger has to be repointed. The URL and the way it authenticates are different, so each Alertmanager route, cron job and script needs its new webhook URL. Nothing else about the pinger changes.

The default wait is shorter here. A heartbeat installed without a window alerts after four minutes of silence. If your Opsgenie heartbeats use ten minutes or an hour, carry those values across (step 2 below) or you'll get alerts you didn't have before.

## The steps

```mermaid
flowchart LR
    A["<b>1. List</b><br/>your Opsgenie<br/>heartbeats"] --> B["<b>2. Install</b><br/>same names,<br/>same intervals"]
    B --> C["<b>3. Repoint</b><br/>send pings to<br/>both for a while"]
    C --> D["<b>4. Switch on</b><br/>and test one"]
    D --> E["<b>5. Retire</b><br/>the Opsgenie<br/>heartbeats"]
```

### 1. List what you have

In Opsgenie, note each heartbeat's name and its interval. That list is all you need to bring.

### 2. Install with the same names and intervals

Turn each line of your list into `name=window`. An Opsgenie interval becomes a window with the same length.

| Opsgenie interval | Write it as |
| --- | --- |
| 5 minutes | `name=5n` |
| 10 minutes | `name=10n` |
| 1 hour | `name=1h` |
| 1 day | `name=1d` |

Minutes are `n`, not `m`. Then run the installer with the whole list:

```bash
scripts/install.sh prod-prometheus=10n nightly-backup=1d queue-export=1h
```

[Setup](setup.md) covers the variables it needs. It prints one webhook URL per heartbeat and leaves the schedule switched off, so nothing can alert yet.

If a heartbeat has no slack in Opsgenie, for instance a job that runs daily with a one-day interval, consider giving it a little more here, such as `26h`. [Choosing the window](setup.md#choosing-the-window) explains why.

### 3. Repoint the pingers, keeping Opsgenie for now

Add the new destination alongside the old one, so both products receive every ping while you check things over.

For Alertmanager, add a second receiver to the route that already sends your Watchdog alert, or add a second route with `continue: true` on the first. The new receiver looks like this:

```yaml
- name: pd-heartbeat
  webhook_configs:
    - url: https://your-instance/api/46/webhook/<token>#heartbeat-prod-prometheus
      send_resolved: false
```

Use `group_interval: 1m` and `repeat_interval: 30s` on its route, and don't give it an authorization block. [Prometheus and Alertmanager](setup.md#prometheus-and-alertmanager) explains both.

For a cron job or script, add a second call after the Opsgenie one, or wrap the job with the [command-line tool](cli.md):

```bash
heartbeat exec nightly-backup -- /opt/backup/run.sh
```

### 4. Switch on and test one

Check that pings are arriving for every heartbeat:

```bash
heartbeat status prod-prometheus
```

When they all say healthy, enable the schedule on the Heartbeat Sweep job. Then stop one pinger you can afford to stop, and watch for the incident. [Try it out](setup.md#4-try-it-out) walks through what you should see.

### 5. Retire the Opsgenie heartbeats

Once a heartbeat has alerted and resolved correctly in PagerDuty, remove its Opsgenie ping and disable or delete the Opsgenie heartbeat. Doing these in that order stops Opsgenie alerting on a heartbeat you've deliberately stopped feeding.

## After the move

Routing by team works differently. All the heartbeats in one Runbook Automation project alert one PagerDuty service. If different teams owned different heartbeats in Opsgenie, either install into one project per service, or keep one service and route with PagerDuty's own rules.

To pause one heartbeat, the way you'd disable it in Opsgenie, use a maintenance window on the PagerDuty service or take that heartbeat's step out of the sweep. [Planned maintenance](operations.md#planned-maintenance) has the detail.

And once you're across, you have something Opsgenie heartbeats didn't offer: the check is a Runbook Automation job, so a missed heartbeat can start a fix as well as an incident.
