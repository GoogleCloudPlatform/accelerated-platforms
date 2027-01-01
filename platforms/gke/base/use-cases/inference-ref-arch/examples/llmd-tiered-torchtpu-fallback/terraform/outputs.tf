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

output "agent_snapshots_bucket_name" {
  description = "GCS bucket storing gVisor Agent Substrate Pod Snapshots."
  value       = google_storage_bucket.agent_snapshots.name
}

output "agent_substrate_namespace" {
  description = "Target Kubernetes namespace for the gVisor Agent Substrate placeholder actor."
  value       = var.agent_substrate_namespace
}

output "reasoning_model" {
  description = "Reasoning model ID."
  value       = var.reasoning_model
}

output "external_gateway_address_name" {
  description = "Named global static IP resource for the external HTTPS Gateway."
  value       = google_compute_global_address.external_router_https.name
}

output "external_gateway_hostname" {
  description = "Public Cloud Endpoints hostname for the Adaptive Model Router."
  value       = local.external_endpoint
}

output "external_gateway_ssl_cert_name" {
  description = "Google-managed SSL certificate resource name for the external HTTPS Gateway."
  value       = google_compute_managed_ssl_certificate.external_router.name
}

output "external_router_ip" {
  description = "Global static IP address for the IAP-protected external HTTPS Gateway."
  value       = google_compute_global_address.external_router_https.address
}

output "external_router_url" {
  description = "Public IAP-protected OpenAI-compatible Adaptive Model Router HTTPS URL."
  value       = "https://${local.external_endpoint}"
}

output "fast_model" {
  description = "Fast model ID."
  value       = var.fast_model
}

output "gemini_decisions_api_url" {
  description = "Optional Gemini Decisions API endpoint for Adaptive Model Router tiering."
  value       = var.gemini_decisions_api_url
}

output "iap_domain" {
  description = "Domain granted IAP access (roles/iap.httpsResourceAccessor)."
  value       = var.iap_domain
}

output "inference_namespace" {
  description = "Target Kubernetes namespace for the tiered LLM serving workloads."
  value       = var.inference_namespace
}

output "inference_service_account" {
  description = "Kubernetes ServiceAccount used by the tiered LLM serving pods."
  value       = "llm-inference-sa"
}

output "internal_gateway_ip" {
  description = "Internal regional VIP of the GKE Inference Gateway (gke-l7-rilb)."
  value       = local.internal_gateway_ip
}

output "monitoring_dashboard_url" {
  description = "Cloud Monitoring dashboard URL for Tiered LLM Serving, DCGM/TPU hardware, and Agent Substrate telemetry."
  value       = "https://console.cloud.google.com/monitoring/dashboards/builder/${basename(google_monitoring_dashboard.tiered_llm_dashboard.id)}?project=${local.cluster_project_id}"
}

output "pallas_cache_bucket_name" {
  description = "GCS bucket storing TorchTPU Pallas compilation caches."
  value       = google_storage_bucket.pallas_cache.name
}

output "proxy_subnet_cidr" {
  description = "CIDR range of the regional Envoy proxy-only subnet used by the internal GKE Inference Gateway."
  value       = var.network_cluster_subnet_proxy_ip_cidr_range
}

output "vllm_snapshots_bucket_name" {
  description = "GCS bucket storing vLLM GPU fallback Pod Snapshots."
  value       = google_storage_bucket.vllm_snapshots.name
}
