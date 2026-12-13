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

locals {
  cluster_wi_principal_prefix = "principal://iam.googleapis.com/projects/${data.google_project.cluster.number}/locations/global/workloadIdentityPools/${data.google_project.cluster.project_id}.svc.id.goog/subject"
  ira_online_gpu_ksa_member   = "${local.cluster_wi_principal_prefix}/ns/${local.ira_online_gpu_kubernetes_namespace_name}/sa/${local.ira_online_gpu_kubernetes_service_account_name}"
}

resource "google_storage_bucket_iam_member" "hub_models_ira_online_gpu_ksa" {
  bucket = data.google_storage_bucket.hub_models.name
  member = local.ira_online_gpu_ksa_member
  role   = local.cluster_gcsfuse_user_role
}

# The vLLM Run:ai Model Streamer reads gs:// models via the Cloud Storage API,
# which calls storage.buckets.get in addition to object reads.
resource "google_storage_bucket_iam_member" "hub_models_ira_online_gpu_ksa_bucket_reader" {
  bucket = data.google_storage_bucket.hub_models.name
  member = local.ira_online_gpu_ksa_member
  role   = "roles/storage.legacyBucketReader"
}

resource "google_storage_bucket_iam_member" "pod_snapshots_ira_online_gpu_ksa" {
  for_each = toset(local.ira_online_gpu_pod_snapshots_enabled ? ["enabled"] : [])

  depends_on = [
    google_storage_bucket.pod_snapshots,
  ]

  bucket = local.ira_online_gpu_pod_snapshots_bucket_name
  member = local.ira_online_gpu_ksa_member
  role   = local.cluster_gcsfuse_user_role
}

# GKE Pod snapshots are deleted by the Pod snapshot controller, which runs as
# the GKE service agent and requires roles/storage.objectUser on the bucket.
resource "google_storage_bucket_iam_member" "pod_snapshots_gke_service_agent" {
  for_each = toset(local.ira_online_gpu_pod_snapshots_enabled ? ["enabled"] : [])

  depends_on = [
    google_storage_bucket.pod_snapshots,
  ]

  bucket = local.ira_online_gpu_pod_snapshots_bucket_name
  member = "serviceAccount:service-${data.google_project.cluster.number}@container-engine-robot.iam.gserviceaccount.com"
  role   = "roles/storage.objectUser"
}
