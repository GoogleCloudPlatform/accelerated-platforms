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

resource "google_monitoring_alert_policy" "tpu_circuit_breaker_open" {
  combiner              = "OR"
  display_name          = "Tiered LLM TPU Circuit Breaker Open (${local.cluster_name})"
  notification_channels = var.monitoring_notification_channels
  project               = data.google_project.cluster.project_id

  conditions {
    display_name = "Router TPU circuit breaker open for >= 5m"

    condition_prometheus_query_language {
      duration = "300s"
      query    = "max(adaptive_router_circuit_breaker_open{cluster=\"${local.cluster_name}\", namespace=\"${var.inference_namespace}\"}) by (tier) > 0"
    }
  }
}

resource "google_monitoring_alert_policy" "high_gpu_fallback_rate" {
  combiner              = "OR"
  display_name          = "Tiered LLM High GPU Fallback Rate (${local.cluster_name})"
  notification_channels = var.monitoring_notification_channels
  project               = data.google_project.cluster.project_id

  conditions {
    display_name = "GPU fallback rate > 0.1 req/s for >= 5m"

    condition_prometheus_query_language {
      duration = "300s"
      query    = "sum(rate(adaptive_router_fallbacks_total{cluster=\"${local.cluster_name}\", namespace=\"${var.inference_namespace}\"}[5m])) by (tier) > 0.1"
    }
  }
}

resource "google_monitoring_alert_policy" "high_vllm_waiting_queue" {
  combiner              = "OR"
  display_name          = "Tiered LLM High vLLM Waiting Queue (${local.cluster_name})"
  notification_channels = var.monitoring_notification_channels
  project               = data.google_project.cluster.project_id

  conditions {
    display_name = "vLLM waiting requests > 20 for >= 5m"

    condition_prometheus_query_language {
      duration = "300s"
      query    = "sum(vllm:num_requests_waiting{cluster=\"${local.cluster_name}\", namespace=\"${var.inference_namespace}\"}) by (llm_model, llm_accelerator) > 20"
    }
  }
}
