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
  cluster_wi_principal_prefix                = "principal://iam.googleapis.com/projects/${data.google_project.cluster.number}/locations/global/workloadIdentityPools/${data.google_project.cluster.project_id}.svc.id.goog/subject"
  kuberay_gmp_frontend_ksa_name              = "kuberay-gmp-frontend"
  kuberay_monitoring_service_account_name    = var.kuberay_monitoring_service_account_name != null ? var.kuberay_monitoring_service_account_name : "${local.unique_identifier_prefix}-kuberay-mon"
  kuberay_monitoring_service_account_project = var.kuberay_monitoring_service_account_project_id != null ? var.kuberay_monitoring_service_account_project_id : var.platform_default_project_id
  kuberay_monitoring_service_account_email   = "${local.kuberay_monitoring_service_account_name}@${local.kuberay_monitoring_service_account_project}.iam.gserviceaccount.com"
  kuberay_monitoring_wi_member               = "${local.cluster_wi_principal_prefix}/ns/${local.namespace}/sa/${local.kuberay_gmp_frontend_ksa_name}"
}

data "google_project" "cluster" {
  project_id = local.cluster_project_id
}

resource "google_service_account" "kuberay_monitoring" {
  for_each = toset(var.kuberay_monitoring_enabled && var.kuberay_monitoring_service_account_name == null ? ["managed"] : [])

  account_id   = local.kuberay_monitoring_service_account_name
  display_name = "GCP Service Account for KubeRay GMP query frontend proxy"
  project      = local.kuberay_monitoring_service_account_project
}

data "google_service_account" "kuberay_monitoring" {
  for_each = toset(var.kuberay_monitoring_enabled ? ["enabled"] : [])

  depends_on = [
    google_service_account.kuberay_monitoring,
  ]

  account_id = local.kuberay_monitoring_service_account_name
  project    = local.kuberay_monitoring_service_account_project
}

resource "google_project_iam_member" "kuberay_monitoring_viewer" {
  for_each = toset(var.kuberay_monitoring_enabled ? ["enabled"] : [])

  member  = "serviceAccount:${data.google_service_account.kuberay_monitoring["enabled"].email}"
  project = local.cluster_project_id
  role    = "roles/monitoring.viewer"
}

resource "google_service_account_iam_member" "kuberay_monitoring_workload_identity" {
  for_each = toset(var.kuberay_monitoring_enabled ? ["enabled"] : [])

  member             = local.kuberay_monitoring_wi_member
  role               = "roles/iam.workloadIdentityUser"
  service_account_id = data.google_service_account.kuberay_monitoring["enabled"].id
}
