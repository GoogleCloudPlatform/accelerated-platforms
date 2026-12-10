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

variable "agent_substrate_namespace" {
  default     = "agent-substrate"
  description = "Kubernetes namespace for the gVisor Agent Substrate placeholder actor."
  type        = string
}

variable "reasoning_model" {
  default     = "deepseek-ai/DeepSeek-V4-Pro"
  description = "Reasoning model ID."
  type        = string
}

variable "external_endpoint_subdomain" {
  default     = "llm-router"
  description = "Subdomain prefix for the Cloud Endpoints HTTPS hostname (<subdomain>.<cluster>.endpoints.<project>.cloud.goog)."
  type        = string
}

variable "fast_model" {
  default     = "google/gemma-4-31b-it"
  description = "Fast model ID."
  type        = string
}

variable "gemini_decisions_api_url" {
  default     = ""
  description = "Optional Gemini Decisions API endpoint URL for dynamic tier classification in the Adaptive Model Router."
  type        = string
}

variable "iap_domain" {
  description = "Cloud Identity / Workspace domain granted roles/iap.httpsResourceAccessor on the external HTTPS Gateway."
  type        = string
}

variable "inference_namespace" {
  default     = "llm-inference"
  description = "Kubernetes namespace where the tiered LLM serving stack and Adaptive Model Router run."
  type        = string
}

variable "internal_gateway_address_name" {
  default     = "llm-tiered-inference-gateway-ip"
  description = "Regional internal static IP name bound to the internal GKE Inference Gateway (gke-l7-rilb)."
  type        = string
}

variable "monitoring_notification_channels" {
  default     = []
  description = "Optional Cloud Monitoring notification channel resource names for tiered LLM alert policies."
  type        = list(string)
}
