[PagerDuty Heartbeat Monitoring](../../README.md) / Terraform sample

# Terraform sample

This sets up PagerDuty Heartbeat Monitoring with Terraform instead of `scripts/install.sh`. It creates the same things: the three Key Storage entries, a ping job and a webhook for each heartbeat, the check job, and the sweep that runs every minute. Use one method or the other in a project, not both, or they'll overwrite each other's jobs.

The sample ships with two heartbeats on a four-minute window, which means an incident opens after four minutes of silence, give or take the minute between checks.

## What you need

Terraform 1.4 or later, `curl`, and the same things the installer needs: a Runbook Automation project, an API token, a PagerDuty API key and the integration key of the service to alert. [Setup](../../docs/setup.md#what-to-have-ready) has the detail.

## Running it

Secrets go in environment variables so they stay out of your files:

```bash
export RUNDECK_AUTH_TOKEN=...          # Runbook Automation API token
export TF_VAR_heartbeat_rba_token=...  # token the check uses; read-only is enough
export TF_VAR_pd_api_key=...
export TF_VAR_pd_routing_key=...
```

Everything else goes in `terraform.tfvars`. Copy the example and edit it:

```bash
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform apply
```

```hcl
rundeck_url   = "https://your-instance.runbook.pagerduty.cloud"
project       = "monitoring"
webhook_user  = "your-login"
webhook_roles = "admin"

heartbeats = {
  "prod-eu-prometheus" = "4n"
  "staging-prometheus" = "4n"
}

sweep_enabled = false
```

Then get the webhook URLs, one per heartbeat:

```bash
terraform output -json webhook_urls
```

Point your pingers at those, exactly as in [Sending heartbeats](../../docs/setup.md#2-send-heartbeats). Once `heartbeat status <name>` says healthy, set `sweep_enabled = true` and apply again. Leaving it off for the first apply is what stops every heartbeat alerting before anything is sending.

## Changing the wait

Each entry in `heartbeats` is a name and how long it may stay silent. Change the value and apply:

```hcl
heartbeats = {
  "prod-eu-prometheus" = "4n"    # 4 minutes
  "queue-export"       = "15n"   # 15 minutes
  "nightly-backup"     = "26h"   # 26 hours
}
```

The units are `n` for minutes, `h`, `d` and `w`. `m` means months in Runbook Automation, so the sample rejects it. Adding a line adds a heartbeat; removing one removes its job, webhook and sweep step.

## Things to know

The check job isn't a normal Terraform resource. It uses conditional steps, and the provider's job resource can't describe those, so the sample imports `jobs/heartbeat-check.yaml` through the API with `curl`. Terraform re-imports it when that file changes and deletes it on `terraform destroy`, but it won't notice if someone edits the job in the UI.

Webhook tokens are only available when a webhook is created. They're kept in Terraform state, so treat the state file as a secret. Renaming a heartbeat creates a new webhook with a new URL.

The three keys are stored in state as hashes, not in clear text.

## What we tested

We applied this to an empty project on Runbook Automation SaaS 6.4 with provider version 1.5.0 on 1 December 2026. A second plan showed no changes. Heartbeats sent through the two webhooks were recorded, one heartbeat left silent opened an incident at the first check after its four minutes ran out, and it resolved a minute after it pinged again. `terraform destroy` removed every job, webhook and key.

We haven't tested the EU region setting, or upgrading a project that was first set up with the installer.
