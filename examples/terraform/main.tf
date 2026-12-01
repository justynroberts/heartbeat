# Heartbeat monitoring for PagerDuty, as Terraform.
# Creates the same things scripts/install.sh does. Use one or the other, not both.

terraform {
  required_version = ">= 1.4"

  required_providers {
    rundeck = {
      source  = "rundeck/rundeck"
      version = "~> 1.5"
    }
  }
}

# The API token is read from the RUNDECK_AUTH_TOKEN environment variable.
provider "rundeck" {
  url         = var.rundeck_url
  api_version = "46"
}

locals {
  group     = "Monitoring/Heartbeats"
  pd_api    = var.pd_region == "eu" ? "https://api.eu.pagerduty.com" : "https://api.pagerduty.com"
  pd_events = var.pd_region == "eu" ? "https://events.eu.pagerduty.com/v2/enqueue" : "https://events.pagerduty.com/v2/enqueue"

  # The check job uses conditional steps, which the provider's job resource cannot express.
  # It is imported from the repo's own definition with the same four substitutions the
  # installer makes.
  check_yaml = replace(replace(replace(replace(
    file("${path.module}/../../jobs/heartbeat-check.yaml"),
    "https://CHANGE-ME.runbook.pagerduty.cloud", var.rundeck_url),
    "keys/project/heartbeat/", "keys/project/${var.project}/"),
    "value: 'https://api.pagerduty.com'", "value: '${local.pd_api}'"),
  "value: 'https://events.pagerduty.com/v2/enqueue'", "value: '${local.pd_events}'")
}

# ---------------------------------------------------------------- keys

resource "rundeck_password" "rba_api_token" {
  path     = "project/${var.project}/rba-api-token"
  password = var.heartbeat_rba_token
}

resource "rundeck_password" "pd_api_key" {
  path     = "project/${var.project}/pd-api-key"
  password = var.pd_api_key
}

resource "rundeck_password" "pd_routing_key" {
  path     = "project/${var.project}/pd-routing-key"
  password = var.pd_routing_key
}

# ---------------------------------------------------------------- one ping job and webhook per heartbeat

resource "rundeck_job" "ping" {
  for_each = var.heartbeats

  project_name = var.project
  name         = "heartbeat-ping-${each.key}"
  group_name   = "${local.group}/Ping"
  description  = "Heartbeat for ${each.key}. Each successful run is one ping. Heartbeat Check finds this job by its exact name, so do not rename it."
  timeout      = "30s"

  command {
    description = "Record ping (no-op; the execution itself is the heartbeat)"

    step_plugin {
      type = "stub-data-step"
      config = {
        data   = "heartbeat=${each.key}\nstatus=ping"
        format = "properties"
      }
    }
  }
}

resource "rundeck_webhook" "ping" {
  for_each = var.heartbeats

  project      = var.project
  name         = "heartbeat-${each.key}"
  user         = var.webhook_user
  roles        = var.webhook_roles
  enabled      = true
  event_plugin = "webhook-run-job"

  config {
    job_id = rundeck_job.ping[each.key].id
  }
}

# ---------------------------------------------------------------- the check job

resource "terraform_data" "check_job" {
  triggers_replace = sha256(local.check_yaml)

  input = {
    url     = var.rundeck_url
    project = var.project
  }

  provisioner "local-exec" {
    command = <<-EOT
      printf '%s' "$CHECK_YAML" | curl -sS --max-time 60 -X POST \
        -H "X-Rundeck-Auth-Token: $RUNDECK_AUTH_TOKEN" -H 'Content-Type: application/yaml' -H 'Accept: application/json' \
        --data-binary @- "$RD_URL/api/46/project/$RD_PROJECT/jobs/import?fileformat=yaml&dupeOption=update" \
        | tr -d ' \n' | grep -q '"failed":\[\]'
    EOT

    environment = {
      CHECK_YAML = local.check_yaml
      RD_URL     = var.rundeck_url
      RD_PROJECT = var.project
    }
  }

  provisioner "local-exec" {
    when    = destroy
    command = <<-EOT
      id=$(curl -sS --max-time 60 -H "X-Rundeck-Auth-Token: $RUNDECK_AUTH_TOKEN" -H 'Accept: application/json' \
        "$RD_URL/api/46/project/$RD_PROJECT/jobs?jobExactFilter=Heartbeat%20Check" | tr -d ' \n' | grep -o '"id":"[^"]*"' | head -1 | cut -d'"' -f4)
      [ -z "$id" ] || curl -sS --max-time 60 --fail -X DELETE -H "X-Rundeck-Auth-Token: $RUNDECK_AUTH_TOKEN" "$RD_URL/api/46/job/$id"
    EOT

    environment = {
      RD_URL     = self.input.url
      RD_PROJECT = self.input.project
    }
  }

  depends_on = [rundeck_password.rba_api_token, rundeck_password.pd_api_key, rundeck_password.pd_routing_key]
}

# ---------------------------------------------------------------- the sweep: one step per heartbeat, every minute

resource "rundeck_job" "sweep" {
  project_name      = var.project
  name              = "Heartbeat Sweep"
  group_name        = local.group
  description       = "Runs Heartbeat Check for every heartbeat, once a minute. One step per heartbeat; a failure for one does not stop the others."
  schedule          = "0 * * ? * * *"
  schedule_enabled  = var.sweep_enabled
  continue_on_error = true
  timeout           = "5m"

  dynamic "command" {
    for_each = var.heartbeats

    content {
      description = "Check ${command.key}"

      job {
        name                 = "Heartbeat Check"
        group_name           = local.group
        args                 = "-heartbeat ${command.key} -recent_filter ${command.value}"
        fail_on_disable      = true
        ignore_notifications = true
      }
    }
  }

  depends_on = [terraform_data.check_job]
}
