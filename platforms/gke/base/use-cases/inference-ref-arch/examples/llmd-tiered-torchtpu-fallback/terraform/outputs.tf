# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

output "external_router_ip" {
  description = "Global static IP address for the IAP-protected external HTTPS Gateway."
  value       = google_compute_global_address.external_router_https.address
}

output "external_router_url" {
  description = "Public IAP-protected OpenAI-compatible Adaptive Model Router HTTPS URL."
  value       = "https://${local.external_endpoint}"
}

output "iap_domain" {
  description = "Domain granted IAP access (roles/iap.httpsResourceAccessor)."
  value       = var.iap_domain
}

output "internal_gateway_ip" {
  description = "Internal regional VIP of the GKE Inference Gateway (gke-l7-rilb)."
  value       = local.internal_gateway_ip
}

output "monitoring_dashboard_url" {
  description = "Cloud Monitoring dashboard URL for Tiered LLM Serving, DCGM/TPU hardware, and Agent Substrate telemetry."
  value       = "https://console.cloud.google.com/monitoring/dashboards/builder/${basename(google_monitoring_dashboard.tiered_llm_dashboard.id)}?project=${local.cluster_project_id}"
}
