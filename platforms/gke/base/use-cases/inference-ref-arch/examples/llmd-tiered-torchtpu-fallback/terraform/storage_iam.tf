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

resource "google_compute_address" "internal_gateway" {
  address_type = "INTERNAL"
  name         = var.internal_gateway_address_name
  project      = data.google_project.cluster.project_id
  purpose      = "SHARED_LOADBALANCER_VIP"
  region       = local.cluster_region
  subnetwork   = local.network_cluster_subnet_node_name
}

resource "google_storage_bucket" "pallas_cache" {
  force_destroy               = true
  location                    = local.cluster_region
  name                        = local.pallas_cache_bucket_name
  project                     = data.google_project.cluster.project_id
  uniform_bucket_level_access = true
}

resource "google_storage_bucket" "vllm_snapshots" {
  force_destroy               = true
  location                    = local.cluster_region
  name                        = local.vllm_snapshots_bucket_name
  project                     = data.google_project.cluster.project_id
  uniform_bucket_level_access = true

  soft_delete_policy {
    retention_duration_seconds = 0
  }
}

resource "google_storage_bucket" "agent_snapshots" {
  force_destroy               = true
  location                    = local.cluster_region
  name                        = local.agent_snapshots_bucket_name
  project                     = data.google_project.cluster.project_id
  uniform_bucket_level_access = true

  soft_delete_policy {
    retention_duration_seconds = 0
  }
}

resource "google_service_account" "llm_serving" {
  account_id   = "${local.cluster_name}-llm-serving"
  display_name = "${local.cluster_name} Tiered LLM Serving WIF SA"
  project      = data.google_project.cluster.project_id
}

resource "google_service_account_iam_member" "llm_serving_wif" {
  member             = "serviceAccount:${data.google_project.cluster.project_id}.svc.id.goog[${var.inference_namespace}/llm-inference-sa]"
  role               = "roles/iam.workloadIdentityUser"
  service_account_id = google_service_account.llm_serving.name
}

resource "google_storage_bucket_iam_member" "llm_serving_hf_models" {
  bucket = local.huggingface_hub_models_bucket_name
  member = "serviceAccount:${google_service_account.llm_serving.email}"
  role   = "roles/storage.objectUser"
}

resource "google_storage_bucket_iam_member" "llm_serving_pallas_cache" {
  bucket = google_storage_bucket.pallas_cache.name
  member = "serviceAccount:${google_service_account.llm_serving.email}"
  role   = "roles/storage.objectUser"
}

resource "google_storage_bucket_iam_member" "llm_serving_vllm_snapshots" {
  bucket = google_storage_bucket.vllm_snapshots.name
  member = "serviceAccount:${google_service_account.llm_serving.email}"
  role   = "roles/storage.objectUser"
}

resource "google_secret_manager_secret_iam_member" "llm_serving_hf_token" {
  member    = "serviceAccount:${google_service_account.llm_serving.email}"
  project   = local.huggingface_secret_manager_project_id
  role      = "roles/secretmanager.secretAccessor"
  secret_id = local.huggingface_hub_access_token_read_secret_manager_secret_name
}

resource "google_storage_bucket_iam_member" "gke_agent_vllm_snapshots" {
  bucket = google_storage_bucket.vllm_snapshots.name
  member = "serviceAccount:service-${data.google_project.cluster.number}@container-engine-robot.iam.gserviceaccount.com"
  role   = "roles/storage.objectAdmin"
}

resource "google_storage_bucket_iam_member" "gke_agent_agent_snapshots" {
  bucket = google_storage_bucket.agent_snapshots.name
  member = "serviceAccount:service-${data.google_project.cluster.number}@container-engine-robot.iam.gserviceaccount.com"
  role   = "roles/storage.objectAdmin"
}
