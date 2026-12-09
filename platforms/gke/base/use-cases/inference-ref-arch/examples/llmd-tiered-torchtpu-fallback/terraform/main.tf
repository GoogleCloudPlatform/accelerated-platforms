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

locals {
  agent_base_manifests_directory       = "${path.module}/manifests/agent_base"
  agent_manifests_directory            = "${path.module}/manifests/agent_substrate"
  agent_snapshots_bucket_name          = "${local.cluster_project_id}-${local.cluster_name}-agent-snapshots"
  agent_substrate_source_dir           = "${path.module}/../../../../agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation"
  external_endpoint                    = "${var.external_endpoint_subdomain}.${local.cluster_name}.endpoints.${local.cluster_project_id}.cloud.goog"
  external_gateway_address_name        = "${local.cluster_name}-router-ip"
  external_gateway_manifests_directory = "${path.module}/manifests/external_gateway"
  external_gateway_name                = "llm-tiered-external-gateway"
  external_gateway_source_dir          = "${path.module}/../../../kubernetes-manifests/tiered-llm-serving/external-gateway"
  external_httproute_name              = "adaptive-model-router-external-route"
  external_ssl_certificate_name        = "${local.cluster_name}-router-cert"
  internal_gateway_ip                  = google_compute_address.internal_gateway.address
  kubeconfig_directory                 = "${path.module}/../../../../../kubernetes/kubeconfig"
  kubeconfig_file                      = "${local.kubeconfig_directory}/${local.kubeconfig_file_name}"
  pallas_cache_bucket_name             = "${local.cluster_project_id}-${local.cluster_name}-pallas-cache"
  router_backend_service_regex         = ".*${var.inference_namespace}-adaptive-model-rout.*-8080.*"
  router_manifests_directory           = "${path.module}/manifests/adaptive_router"
  router_service_name                  = "adaptive-model-router"
  router_service_port                  = 8080
  router_source_dir                    = "${path.module}/../../../kubernetes-manifests/tiered-llm-serving/adaptive-model-router"
  serving_manifests_directory          = "${path.module}/manifests/serving_stack"
  vllm_snapshots_bucket_name           = "${local.cluster_project_id}-${local.cluster_name}-vllm-snapshots"

  cluster_services = [
    "certificatemanager.googleapis.com",
    "endpoints.googleapis.com",
    "iap.googleapis.com",
    "servicemanagement.googleapis.com",
  ]
}

data "google_project" "cluster" {
  project_id = local.cluster_project_id
}

data "local_file" "kubeconfig" {
  filename = local.kubeconfig_file
}

resource "google_project_service" "cluster" {
  for_each = toset(local.cluster_services)

  disable_dependent_services = false
  disable_on_destroy         = false
  project                    = data.google_project.cluster.project_id
  service                    = each.value
}
