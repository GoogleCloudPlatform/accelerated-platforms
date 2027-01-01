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
  cluster_wi_principal_prefix = "principal://iam.googleapis.com/projects/${data.google_project.cluster.number}/locations/global/workloadIdentityPools/${data.google_project.cluster.project_id}.svc.id.goog/subject"
  llm_serving_wi_member       = "${local.cluster_wi_principal_prefix}/ns/${var.inference_namespace}/sa/llm-inference-sa"
}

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

  hierarchical_namespace {
    enabled = true
  }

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

  hierarchical_namespace {
    enabled = true
  }

  soft_delete_policy {
    retention_duration_seconds = 0
  }
}

resource "google_storage_bucket_iam_member" "llm_serving_hf_models" {
  bucket = local.huggingface_hub_models_bucket_name
  member = local.llm_serving_wi_member
  role   = "roles/storage.objectViewer"
}

resource "google_storage_bucket_iam_member" "llm_serving_hf_models_bucket_reader" {
  bucket = local.huggingface_hub_models_bucket_name
  member = local.llm_serving_wi_member
  role   = "roles/storage.legacyBucketReader"
}

resource "google_storage_bucket_iam_member" "llm_serving_pallas_cache" {
  bucket = google_storage_bucket.pallas_cache.name
  member = local.llm_serving_wi_member
  role   = "roles/storage.objectUser"
}

resource "google_storage_bucket_iam_member" "llm_serving_vllm_snapshots" {
  bucket = google_storage_bucket.vllm_snapshots.name
  member = local.llm_serving_wi_member
  role   = "roles/storage.objectUser"
}

resource "google_secret_manager_secret_iam_member" "llm_serving_hf_token" {
  member    = local.llm_serving_wi_member
  project   = local.huggingface_secret_manager_project_id
  role      = "roles/secretmanager.secretAccessor"
  secret_id = local.huggingface_hub_access_token_read_secret_manager_secret_name
}

# GKE Pod snapshot controller runs as the GKE service agent and requires
# roles/storage.objectUser to manage and delete snapshots in the bucket.
resource "google_storage_bucket_iam_member" "gke_agent_vllm_snapshots" {
  bucket = google_storage_bucket.vllm_snapshots.name
  member = "serviceAccount:service-${data.google_project.cluster.number}@container-engine-robot.iam.gserviceaccount.com"
  role   = "roles/storage.objectUser"
}

# Agent Substrate PodSnapshotStorageConfig uses tokenSource: federatedP4SA:
# the GKE node service agent (gcp-sa-gkenode) requires roles/storage.admin to
# mint path-restricted downscoped tokens, and the GKE service agent
# (container-engine-robot) requires roles/storage.objectUser for controller
# snapshot cleanup, with no bucket IAM granted to any workload KSA.
resource "google_storage_bucket_iam_member" "gke_node_agent_snapshots" {
  bucket = google_storage_bucket.agent_snapshots.name
  member = "serviceAccount:service-${data.google_project.cluster.number}@gcp-sa-gkenode.iam.gserviceaccount.com"
  role   = "roles/storage.admin"
}

resource "google_storage_bucket_iam_member" "gke_agent_agent_snapshots" {
  bucket = google_storage_bucket.agent_snapshots.name
  member = "serviceAccount:service-${data.google_project.cluster.number}@container-engine-robot.iam.gserviceaccount.com"
  role   = "roles/storage.objectUser"
}
