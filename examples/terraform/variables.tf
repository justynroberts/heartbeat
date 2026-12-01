variable "rundeck_url" {
  description = "Runbook Automation base URL, no trailing slash."
  type        = string
}

variable "project" {
  description = "Existing project to install into."
  type        = string
}

variable "heartbeats" {
  description = "Heartbeat name => how long it may stay silent before an incident opens. n = minutes, h = hours, d = days, w = weeks."
  type        = map(string)
  default = {
    "prod-eu-prometheus" = "4n"
    "staging-prometheus" = "4n"
  }

  validation {
    condition     = alltrue([for name, window in var.heartbeats : can(regex("^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$", name)) && can(regex("^[1-9][0-9]*[nhdw]$", window))])
    error_message = "Names may use letters, digits, dots, dashes and underscores. Windows are a number and a unit: n (minutes), h, d or w. \"m\" means months and is not accepted."
  }
}

variable "webhook_user" {
  description = "User the webhooks run the ping jobs as."
  type        = string
}

variable "webhook_roles" {
  description = "Comma-separated roles for the webhooks. They must be allowed to run jobs in the project."
  type        = string
}

variable "sweep_enabled" {
  description = "Turn the every-minute schedule on. Leave false until heartbeats are arriving."
  type        = bool
  default     = false
}

variable "pd_region" {
  description = "PagerDuty service region: us or eu."
  type        = string
  default     = "us"

  validation {
    condition     = contains(["us", "eu"], var.pd_region)
    error_message = "pd_region must be us or eu."
  }
}

variable "heartbeat_rba_token" {
  description = "API token the check uses to read executions. Read-only is enough."
  type        = string
  sensitive   = true
}

variable "pd_api_key" {
  description = "PagerDuty REST API key. Read-only is enough."
  type        = string
  sensitive   = true
}

variable "pd_routing_key" {
  description = "Events API v2 integration key of the PagerDuty service to alert."
  type        = string
  sensitive   = true
}
