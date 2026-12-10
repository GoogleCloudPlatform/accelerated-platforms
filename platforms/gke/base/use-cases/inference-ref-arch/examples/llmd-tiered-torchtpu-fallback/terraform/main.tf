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
  agent_snapshots_bucket_name   = "${local.cluster_project_id}-${local.cluster_name}-agent-snapshots"
  external_endpoint             = "${var.external_endpoint_subdomain}.${local.cluster_name}.endpoints.${local.cluster_project_id}.cloud.goog"
  external_gateway_address_name = "${local.cluster_name}-router-ip"
  external_ssl_certificate_name = "${local.cluster_name}-router-cert"
  internal_gateway_ip           = google_compute_address.internal_gateway.address
  pallas_cache_bucket_name      = "${local.cluster_project_id}-${local.cluster_name}-pallas-cache"
  vllm_snapshots_bucket_name    = "${local.cluster_project_id}-${local.cluster_name}-vllm-snapshots"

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

resource "google_project_service" "cluster" {
  for_each = toset(local.cluster_services)

  disable_dependent_services = false
  disable_on_destroy         = false
  project                    = data.google_project.cluster.project_id
  service                    = each.value
}
