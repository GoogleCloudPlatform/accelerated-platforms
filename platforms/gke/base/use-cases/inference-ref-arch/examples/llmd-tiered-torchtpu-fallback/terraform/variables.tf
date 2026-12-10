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
  description = "Kubernetes namespace for the gVisor Agent Substrate Sandbox Fleet."
  type        = string
}

variable "antigravity_actor_replicas" {
  default     = 1
  description = "Number of Antigravity Actor sandbox replicas to run in the Agent Substrate fleet."
  type        = number
}

variable "antigravity_worktree_storage_size" {
  default     = "20Gi"
  description = "PVC storage size for the Antigravity Actor local Git worktree."
  type        = string
}

variable "reasoning_model" {
  default     = "deepseek-ai/DeepSeek-V4-Pro"
  description = "Tier 1 deep reasoning Hugging Face model ID (e.g., deepseek-ai/DeepSeek-V4-Pro, moonshotai/Kimi-K3.1-Pro, Qwen/Qwen4-Max, zai-org/GLM-5.4, mistralai/Mistral-Large-4)."
  type        = string
}

variable "external_endpoint_subdomain" {
  default     = "llm-router"
  description = "Subdomain prefix for the Cloud Endpoints HTTPS hostname (<subdomain>.<cluster>.endpoints.<project>.cloud.goog)."
  type        = string
}

variable "fast_model" {
  default     = "google/gemma-4-31b-it"
  description = "Tier 2 fast / tool-call Hugging Face model ID (e.g., google/gemma-4-31b-it, Qwen/Qwen4-35B, mistralai/Mistral-Small-4)."
  type        = string
}

variable "gemini_decisions_api_url" {
  default     = ""
  description = "Optional Gemini Decisions API endpoint URL for dynamic tier classification in the Adaptive Model Router."
  type        = string
}

variable "iap_domain" {
  default     = "gcp.solutions"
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

variable "router_replicas" {
  default     = 2
  description = "Number of Adaptive Model Router replicas."
  type        = number
}
