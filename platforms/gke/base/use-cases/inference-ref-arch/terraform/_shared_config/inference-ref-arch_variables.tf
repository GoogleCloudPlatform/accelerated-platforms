# Copyright 2025 Google LLC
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

#
# Configuration dependencies
# - shared_config/platform_variables.tf
#

locals {
  ira_inference_perf_bench_manifests_directory                 = "${path.module}/../../kubernetes-manifests/inference-perf-bench"
  ira_async_cpu_load_generator_image_url                       = var.ira_async_cpu_load_generator_image_url != null ? var.ira_async_cpu_load_generator_image_url : "${local.cloudbuild_ar_image_repository_url}/cpu/async-load-generator:latest"
  ira_async_cpu_load_generator_kubernetes_namespace_name       = var.ira_async_cpu_load_generator_kubernetes_namespace_name != null ? var.ira_async_cpu_load_generator_kubernetes_namespace_name : "${local.unique_identifier_prefix}-async-load-generator-cpu"
  ira_async_cpu_load_generator_kubernetes_service_account_name = var.ira_async_cpu_load_generator_kubernetes_service_account_name != null ? var.ira_async_cpu_load_generator_kubernetes_service_account_name : "${local.unique_identifier_prefix}-async-load-generator-cpu"

  ira_async_cpu_pubsub_subscriber_image_url                       = var.ira_async_cpu_pubsub_subscriber_image_url != null ? var.ira_async_cpu_pubsub_subscriber_image_url : "${local.cloudbuild_ar_image_repository_url}/cpu/async-pubsub-subscriber:latest"
  ira_async_cpu_pubsub_subscriber_kubernetes_namespace_name       = var.ira_async_cpu_pubsub_subscriber_kubernetes_namespace_name != null ? var.ira_async_cpu_pubsub_subscriber_kubernetes_namespace_name : "${local.unique_identifier_prefix}-async-pubsub-subscriber-cpu"
  ira_async_cpu_pubsub_subscriber_kubernetes_service_account_name = var.ira_async_cpu_pubsub_subscriber_kubernetes_service_account_name != null ? var.ira_async_cpu_pubsub_subscriber_kubernetes_service_account_name : "${local.unique_identifier_prefix}-async-pubsub-subscriber-cpu"

  ira_async_gpu_kubernetes_namespace_name       = var.ira_async_gpu_kubernetes_namespace_name != null ? var.ira_async_gpu_kubernetes_namespace_name : "${local.unique_identifier_prefix}-batch-gpu"
  ira_async_gpu_kubernetes_service_account_name = var.ira_async_gpu_kubernetes_service_account_name != null ? var.ira_async_gpu_kubernetes_service_account_name : "${local.unique_identifier_prefix}-batch-gpu"
  ira_async_gpu_vllm_image_url                  = var.ira_async_gpu_vllm_image_url != null ? var.ira_async_gpu_vllm_image_url : "${local.cloudbuild_ar_image_repository_url}/vllm/batch-gpu:latest"

  ira_async_pubsub_prompt_messages_subscription_dead_letter_name = var.ira_async_pubsub_prompt_messages_subscription_dead_letter_name != null ? var.ira_async_pubsub_prompt_messages_subscription_dead_letter_name : "${local.unique_identifier_prefix}-prompt-messages-subscription-dead-letter"
  ira_async_pubsub_prompt_messages_subscription_name             = var.ira_async_pubsub_prompt_messages_subscription_name != null ? var.ira_async_pubsub_prompt_messages_subscription_name : "${local.unique_identifier_prefix}-prompt-messages-subscription"
  ira_async_pubsub_prompt_messages_topic_dead_letter_name        = var.ira_async_pubsub_prompt_messages_topic_dead_letter_name != null ? var.ira_async_pubsub_prompt_messages_topic_dead_letter_name : "${local.unique_identifier_prefix}-prompt-messages-topic-dead-letter"
  ira_async_pubsub_prompt_messages_topic_name                    = var.ira_async_pubsub_prompt_messages_topic_name != null ? var.ira_async_pubsub_prompt_messages_topic_name : "${local.unique_identifier_prefix}-prompt-messages-topic"

  ira_offline_batch_cpu_dataset_downloader_image_url                       = var.ira_offline_batch_cpu_dataset_downloader_image_url != null ? var.ira_offline_batch_cpu_dataset_downloader_image_url : "${local.cloudbuild_ar_image_repository_url}/cpu/offline-batch-dataset-downloader:latest"
  ira_offline_batch_cpu_dataset_downloader_kubernetes_namespace_name       = var.ira_offline_batch_cpu_dataset_downloader_kubernetes_namespace_name != null ? var.ira_offline_batch_cpu_dataset_downloader_kubernetes_namespace_name : "${local.unique_identifier_prefix}-offline-batch-dataset-downloader-cpu"
  ira_offline_batch_cpu_dataset_downloader_kubernetes_service_account_name = var.ira_offline_batch_cpu_dataset_downloader_kubernetes_service_account_name != null ? var.ira_offline_batch_cpu_dataset_downloader_kubernetes_service_account_name : "${local.unique_identifier_prefix}-offline-batch-dataset-downloader-cpu"

  ira_offline_batch_cpu_worker_image_url                       = var.ira_offline_batch_cpu_worker_image_url != null ? var.ira_offline_batch_cpu_worker_image_url : "${local.cloudbuild_ar_image_repository_url}/cpu/offline-batch-worker:latest"
  ira_offline_batch_cpu_worker_kubernetes_namespace_name       = var.ira_offline_batch_cpu_worker_kubernetes_namespace_name != null ? var.ira_offline_batch_cpu_worker_kubernetes_namespace_name : "${local.unique_identifier_prefix}-offline-batch-worker-cpu"
  ira_offline_batch_cpu_worker_kubernetes_service_account_name = var.ira_offline_batch_cpu_worker_kubernetes_service_account_name != null ? var.ira_offline_batch_cpu_worker_kubernetes_service_account_name : "${local.unique_identifier_prefix}-offline-batch-worker-cpu"

  ira_offline_batch_dataset_bucket_name = var.ira_offline_batch_dataset_bucket_name != null ? var.ira_offline_batch_dataset_bucket_name : "${local.ira_offline_batch_project_id}-${local.unique_identifier_prefix}-dataset"

  ira_offline_batch_gpu_kubernetes_namespace_name       = var.ira_offline_batch_gpu_kubernetes_namespace_name != null ? var.ira_offline_batch_gpu_kubernetes_namespace_name : "${local.unique_identifier_prefix}-offline-batch-gpu"
  ira_offline_batch_gpu_kubernetes_service_account_name = var.ira_offline_batch_gpu_kubernetes_service_account_name != null ? var.ira_offline_batch_gpu_kubernetes_service_account_name : "${local.unique_identifier_prefix}-offline-batch-gpu"
  ira_offline_batch_gpu_vllm_image_url                  = var.ira_offline_batch_gpu_vllm_image_url != null ? var.ira_offline_batch_gpu_vllm_image_url : "${local.cloudbuild_ar_image_repository_url}/vllm/offline-batch-gpu:latest"

  ira_offline_batch_project_id = var.ira_offline_batch_project_id != null ? var.ira_offline_batch_project_id : var.platform_default_project_id

  ira_online_gpu_diffusers_flux_image_url             = var.ira_online_gpu_diffusers_flux_image_url != null ? var.ira_online_gpu_diffusers_flux_image_url : "${local.cloudbuild_ar_image_repository_url}/gpu-diffusers/flux:latest"
  ira_online_gpu_diffusers_sglang_diffusers_image_url = var.ira_online_gpu_sglang_diffusers_image_url != null ? var.ira_online_gpu_sglang_diffusers_image_url : "${local.cloudbuild_ar_image_repository_url}/gpu/sglang:latest"
  ira_online_gpu_dynamo_etcd_image_url                = var.ira_online_gpu_dynamo_etcd_image_url
  ira_online_gpu_dynamo_trtllm_image_url              = var.ira_online_gpu_dynamo_trtllm_image_url != null ? var.ira_online_gpu_dynamo_trtllm_image_url : "${local.cloudbuild_ar_image_repository_url}/gpu/dynamo-trtllm:latest"
  ira_online_gpu_kubernetes_namespace_name            = var.ira_online_gpu_kubernetes_namespace_name != null ? var.ira_online_gpu_kubernetes_namespace_name : "${local.unique_identifier_prefix}-online-gpu"
  ira_online_gpu_kubernetes_service_account_name      = var.ira_online_gpu_kubernetes_service_account_name != null ? var.ira_online_gpu_kubernetes_service_account_name : "${local.unique_identifier_prefix}-online-gpu"
  ira_online_gpu_pod_snapshots_bucket_name            = var.ira_online_gpu_pod_snapshots_bucket_name != null ? var.ira_online_gpu_pod_snapshots_bucket_name : "${var.platform_default_project_id}-${local.unique_identifier_prefix}-pod-snapshots"
  ira_online_gpu_pod_snapshots_enabled                = coalesce(var.ira_online_gpu_pod_snapshots_enabled, var.cluster_addons_pod_snapshots_enabled)
  ira_online_gpu_trtllm_image_url                     = var.ira_online_gpu_trtllm_image_url
  ira_online_gpu_vllm_image_url                       = var.ira_online_gpu_vllm_image_url != null ? var.ira_online_gpu_vllm_image_url : "${local.cloudbuild_ar_image_repository_url}/vllm/gpu:latest"
  ira_online_gpu_vllm_kv_offloading_image_url         = var.ira_online_gpu_vllm_kv_offloading_image_url
  ira_online_gpu_vllm_podsnapshot_image_url           = var.ira_online_gpu_vllm_podsnapshot_image_url
  ira_online_gpu_vllm_runai_image_url                 = var.ira_online_gpu_vllm_runai_image_url

  ira_cpu_k6_benchmark_image_url = var.ira_cpu_k6_benchmark_image_url != null ? var.ira_cpu_k6_benchmark_image_url : "${local.cloudbuild_ar_image_repository_url}/cpu/k6-benchmark:latest"

  ira_online_tpu_kubernetes_namespace_name       = var.ira_online_tpu_kubernetes_namespace_name != null ? var.ira_online_tpu_kubernetes_namespace_name : "${local.unique_identifier_prefix}-online-tpu"
  ira_online_tpu_kubernetes_service_account_name = var.ira_online_tpu_kubernetes_service_account_name != null ? var.ira_online_tpu_kubernetes_service_account_name : "${local.unique_identifier_prefix}-online-tpu"
  ira_online_tpu_max_diffusion_sdxl_image_url    = var.ira_online_tpu_max_diffusion_sdxl_image_url != null ? var.ira_online_tpu_max_diffusion_sdxl_image_url : "${local.cloudbuild_ar_image_repository_url}/tpu-max-diffusion/sdxl:latest"
  ira_online_tpu_vllm_image_url                  = var.ira_online_tpu_vllm_image_url != null ? var.ira_online_tpu_vllm_image_url : "${local.cloudbuild_ar_image_repository_url}/vllm/tpu:latest"

  ira_inference_perf_ksa_project_roles_list                = ["roles/logging.viewer", "roles/monitoring.viewer", "roles/monitoring.metricsScopesViewer", "roles/storage.bucketViewer"]
  ira_inference_perf_bench_kubernetes_service_account_name = var.ira_inference_perf_bench_kubernetes_service_account_name != null ? var.ira_inference_perf_bench_kubernetes_service_account_name : "${local.unique_identifier_prefix}-inference-perf-bench"
  # The llm-d-benchmark harness creates this KSA itself during run steps 0-6.
  # The name is a fixed default in llm-d-benchmark
  # (config/templates/values/defaults.yaml -> serviceAccount.name) and is NOT
  # prefixed with local.unique_identifier_prefix, so it must be matched verbatim.
  ira_llmd_benchmark_kubernetes_service_account_name = var.ira_llmd_benchmark_kubernetes_service_account_name != null ? var.ira_llmd_benchmark_kubernetes_service_account_name : "inference-perf-runner"
  hub_models_bucket_bench_results_name               = var.hub_models_bucket_bench_results_name != null ? var.hub_models_bucket_bench_results_name : "${local.unique_identifier_prefix}-bench-results"
  hub_models_bucket_bench_dataset_name               = var.hub_models_bucket_bench_dataset_name != null ? var.hub_models_bucket_bench_dataset_name : "${local.unique_identifier_prefix}-bench-dataset"

}

variable "ira_async_cpu_load_generator_image_url" {
  default     = null
  description = "The URL for the CPU batch load generator container image."
  type        = string
}

variable "ira_async_cpu_load_generator_kubernetes_namespace_name" {
  default     = null
  description = "The Kubernetes namespace for the batch CPU load generator workloads."
  type        = string
}

variable "ira_async_cpu_load_generator_kubernetes_service_account_name" {
  default     = null
  description = "The Kubernetes service account for the batch CPU load generator workloads."
  type        = string
}

variable "ira_async_cpu_pubsub_subscriber_image_url" {
  default     = null
  description = "The URL for the CPU batch pubsub subscriber container image."
  type        = string
}

variable "ira_async_cpu_pubsub_subscriber_kubernetes_namespace_name" {
  default     = null
  description = "The Kubernetes namespace for the batch CPU pubsub subscriber workloads."
  type        = string
}

variable "ira_async_cpu_pubsub_subscriber_kubernetes_service_account_name" {
  default     = null
  description = "The Kubernetes service account for the batch CPU pubsub subscriber workloads."
  type        = string
}

variable "ira_async_gpu_kubernetes_namespace_name" {
  default     = null
  description = "The Kubernetes namespace for the batch GPU inference workloads."
  type        = string
}

variable "ira_async_gpu_kubernetes_service_account_name" {
  default     = null
  description = "The Kubernetes service account for the batch GPU inference workloads."
  type        = string
}

variable "ira_async_gpu_vllm_image_url" {
  default     = "docker.io/vllm/vllm-openai:v0.11.2"
  description = "The URL for the batch GPU vLLM container image."
  type        = string
}

variable "ira_async_pubsub_prompt_messages_subscription_dead_letter_name" {
  default     = null
  description = "The name of the dead letter subscription for prompt messages."
  type        = string
}

variable "ira_async_pubsub_prompt_messages_subscription_name" {
  default     = null
  description = "The name of the Pub/Sub subscription for prompt messages."
  type        = string
}

variable "ira_async_pubsub_prompt_messages_topic_dead_letter_name" {
  default     = null
  description = "The name of the dead letter topic for prompt messages."
  type        = string
}

variable "ira_async_pubsub_prompt_messages_topic_name" {
  default     = null
  description = "The name of the Pub/Sub topic for prompt messages."
  type        = string
}

variable "ira_offline_batch_cpu_dataset_downloader_image_url" {
  default     = null
  description = "The URL for the CPU offline batch dataset downloader container image."
  type        = string
}

variable "ira_offline_batch_cpu_dataset_downloader_kubernetes_namespace_name" {
  default     = null
  description = "The Kubernetes namespace for the offline batch CPU dataset downloader workloads."
  type        = string
}

variable "ira_offline_batch_cpu_dataset_downloader_kubernetes_service_account_name" {
  default     = null
  description = "The Kubernetes service account for the offline batch CPU dataset downloader workloads."
  type        = string
}

variable "ira_offline_batch_cpu_worker_image_url" {
  default     = null
  description = "The URL for the CPU offline batch worker container image."
  type        = string
}

variable "ira_offline_batch_cpu_worker_kubernetes_namespace_name" {
  default     = null
  description = "The Kubernetes namespace for the offline batch CPU worker workloads."
  type        = string
}

variable "ira_offline_batch_cpu_worker_kubernetes_service_account_name" {
  default     = null
  description = "The Kubernetes service account for the offline batch CPU worker workloads."
  type        = string
}

variable "ira_offline_batch_dataset_bucket_name" {
  default     = null
  description = "The name of the Cloud Storage bucket used to store the offline batch dataset."
  type        = string
}

variable "ira_offline_batch_gpu_kubernetes_namespace_name" {
  default     = null
  description = "The Kubernetes namespace for the offline batch GPU inference workloads."
  type        = string
}

variable "ira_offline_batch_gpu_kubernetes_service_account_name" {
  default     = null
  description = "The Kubernetes service account for the offline batch GPU inference workloads."
  type        = string
}

variable "ira_offline_batch_gpu_vllm_image_url" {
  default     = "docker.io/vllm/vllm-openai:v0.11.2"
  description = "The URL for the batch GPU vLLM container image."
  type        = string
}

variable "ira_offline_batch_project_id" {
  default     = null
  description = "The GCP project ID for the offline batch inference workloads."
  type        = string
}

variable "ira_online_gpu_diffusers_flux_image_url" {
  default     = null
  description = "The URL for the GPU Diffusers Flux container image."
  type        = string
}

variable "ira_online_gpu_dynamo_etcd_image_url" {
  default     = "registry.k8s.io/etcd:3.5.17-0@sha256:b4a9e4a7e1cf08844c7c4db6a19cab380fbf0aad702b8c01e578e9543671b9f9"
  description = "The URL for the etcd container image used by NVIDIA Dynamo discovery."
  type        = string
}

variable "ira_online_gpu_dynamo_trtllm_image_url" {
  default     = null
  description = "The URL for the NVIDIA Dynamo TensorRT-LLM runtime container image that the images/gpu/dynamo_trtllm terraservice builds from container-images/gpu/dynamo-trtllm."
  type        = string
}

variable "ira_cpu_k6_benchmark_image_url" {
  default     = null
  description = "The URL for the k6 benchmark container image."
  type        = string
}

variable "ira_online_gpu_kubernetes_namespace_name" {
  default     = null
  description = "The Kubernetes namespace for the online GPU inference workloads."
  type        = string
}

variable "ira_online_gpu_kubernetes_service_account_name" {
  default     = null
  description = "The Kubernetes service account for the online GPU inference workloads."
  type        = string
}

variable "ira_online_gpu_pod_snapshots_bucket_name" {
  default     = null
  description = "The name of the Cloud Storage bucket used to store GKE Pod snapshots. Defaults to '<project>-<prefix>-pod-snapshots'."
  type        = string
}

variable "ira_online_gpu_pod_snapshots_enabled" {
  default     = null
  description = "Deprecated: use cluster_addons_pod_snapshots_enabled instead. Whether to provision the Cloud Storage bucket and IAM bindings required by GKE Pod snapshots for online GPU inference. When null, defaults to cluster_addons_pod_snapshots_enabled."
  type        = bool
}

variable "ira_online_gpu_rapid_cache_ingest_on_write" {
  default     = false
  description = "Whether the Rapid Cache caches for the model bucket also ingest objects when they are written to the bucket. In our tests, a cache ingested only writes from clients in its own zone. If false, a cache ingests data after a read miss in its zone."
  type        = bool
}

variable "ira_online_gpu_rapid_cache_ttl" {
  default     = "604800s"
  description = "How long data stays in the Rapid Cache caches for the model bucket after it was last read, in seconds with an 's' suffix."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+s$", var.ira_online_gpu_rapid_cache_ttl)) && try(tonumber(trimsuffix(var.ira_online_gpu_rapid_cache_ttl, "s")) >= 86400 && tonumber(trimsuffix(var.ira_online_gpu_rapid_cache_ttl, "s")) <= 604800, false)
    error_message = "'ira_online_gpu_rapid_cache_ttl' must be between \"86400s\" (1 day) and \"604800s\" (7 days)."
  }
}

variable "ira_online_gpu_rapid_cache_zones" {
  default     = []
  description = "The zones in which to create a Rapid Cache cache for the model bucket, for example [\"us-central1-b\", \"us-central1-c\"]. A cache only serves clients in its own zone. If the list is empty, no caches are created."
  type        = list(string)

  validation {
    condition     = alltrue([for z in var.ira_online_gpu_rapid_cache_zones : can(regex("^[a-z]+-[a-z]+[0-9]+-[a-z]$", z))])
    error_message = "Each entry in 'ira_online_gpu_rapid_cache_zones' must be a valid Google Cloud zone name, such as \"us-central1-b\"."
  }
}

variable "ira_online_gpu_sglang_diffusers_image_url" {
  default     = null
  description = "The URL for the GPU SGLang Diffusers container image."
  type        = string
}

variable "ira_online_gpu_trtllm_image_url" {
  default     = "nvcr.io/nvidia/tensorrt-llm/release:1.4.0rc2@sha256:93a3eaf1fa574813d608a7147735134bcfbd06d18d1aa98e8ee0d5da09e51e3a"
  description = "The URL for the GPU TensorRT-LLM container image."
  type        = string
}

variable "ira_online_gpu_vllm_image_url" {
  default     = "docker.io/vllm/vllm-openai:v0.11.2"
  description = "The URL for the GPU vLLM container image."
  type        = string
}

variable "ira_online_gpu_vllm_kv_offloading_image_url" {
  default     = "vllm/vllm-openai:v0.26.0"
  description = "The URL for the GPU vLLM container image with KV cache offloading."
  type        = string
}

variable "ira_online_gpu_vllm_podsnapshot_image_url" {
  default     = "vllm/vllm-openai:v0.26.0"
  description = "The URL for the GPU vLLM container image validated with GKE Pod snapshots."
  type        = string
}

variable "ira_online_gpu_vllm_runai_image_url" {
  default     = "vllm/vllm-openai:v0.26.0"
  description = "The URL for the GPU vLLM container image with the NVIDIA Run:ai Model Streamer."
  type        = string
}

variable "ira_online_tpu_kubernetes_namespace_name" {
  default     = null
  description = "The Kubernetes namespace for the online TPU inference workloads."
  type        = string
}

variable "ira_online_tpu_kubernetes_service_account_name" {
  default     = null
  description = "The Kubernetes service account for the online TPU inference workloads."
  type        = string
}

variable "ira_online_tpu_max_diffusion_sdxl_image_url" {
  default     = null
  description = "The URL for the TPU MaxDiffusion SDXL container image."
  type        = string
}

variable "ira_online_tpu_vllm_image_url" {
  default     = "docker.io/vllm/vllm-tpu:v0.11.1"
  description = "The URL for the TPU vLLM container image."
  type        = string
}

variable "ira_inference_perf_bench_kubernetes_service_account_name" {
  default     = null
  description = "The Kubernetes service account for the inference-perf benchmarking job."
  type        = string
}

variable "ira_llmd_benchmark_kubernetes_service_account_name" {
  default     = null
  description = "The Kubernetes service account created by the llm-d-benchmark harness. Must match serviceAccount.name in the harness config; override only if that default is changed."
  type        = string
}

variable "hub_models_bucket_bench_results_name" {
  default     = null
  description = "The GCS bucket name for storage of inference-perf results."
  type        = string
}

variable "hub_models_bucket_bench_dataset_name" {
  default     = null
  description = "The GCS bucket name for storage of inference-perf dataset."
  type        = string
}

variable "enable_gpu" {
  default     = false
  description = "Turns on inference-perf resources for GPU cluster"
  type        = bool
}

variable "enable_tpu" {
  default     = false
  description = "Turns on inference-perf resources for TPU cluster"
  type        = bool
}
