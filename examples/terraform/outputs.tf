output "webhook_urls" {
  description = "Where each heartbeat is sent. The token in the URL is the credential."
  sensitive   = true
  value = {
    for name, hook in rundeck_webhook.ping :
    name => "${var.rundeck_url}/api/46/webhook/${hook.auth_token}#heartbeat-${name}"
  }
}

output "windows" {
  description = "How long each heartbeat may stay silent before an incident opens."
  value       = var.heartbeats
}
