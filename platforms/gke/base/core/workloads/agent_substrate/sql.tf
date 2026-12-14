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
  ate_cloudsql_connection_name = "${local.ate_cloudsql_project_id}:${local.ate_cloudsql_region}:${google_sql_database_instance.ate.name}"
  ate_db_iam_user              = trimsuffix(data.google_service_account.ate_api_server.email, ".gserviceaccount.com")
  ate_postgres_password        = substr(sha256(tls_private_key.postgres_password.private_key_pem), 0, 32)
}

resource "google_project_service" "sqladmin" {
  disable_on_destroy = false
  project            = local.ate_cloudsql_project_id
  service            = "sqladmin.googleapis.com"
}

data "google_compute_network" "cluster" {
  name    = local.network_cluster_network_name
  project = local.cluster_project_id
}

# The private services access connection and the Cloud SQL reserved range are
# managed by the networking terraservice, because a VPC network has a single
# servicenetworking.googleapis.com connection that is shared with other
# workloads.
data "google_compute_global_address" "cloudsql_ip_range" {
  name    = local.network_cluster_private_services_access_cloudsql_range_name
  project = local.cluster_project_id

  lifecycle {
    precondition {
      condition     = var.network_cluster_private_services_access_cloudsql_enabled
      error_message = "The agent_substrate workload requires private services access for Cloud SQL. Set network_cluster_private_services_access_cloudsql_enabled to true and apply the networking terraservice first."
    }
  }
}

resource "google_sql_database_instance" "ate" {
  depends_on = [
    data.google_compute_global_address.cloudsql_ip_range,
    google_project_service.sqladmin,
  ]

  database_version    = "POSTGRES_18"
  deletion_protection = false
  name                = local.ate_cloudsql_instance_name
  project             = local.ate_cloudsql_project_id
  region              = local.ate_cloudsql_region

  settings {
    edition = var.ate_cloudsql_edition
    tier    = var.ate_cloudsql_tier

    backup_configuration {
      enabled                        = true
      point_in_time_recovery_enabled = true
    }

    database_flags {
      name  = "cloudsql.iam_authentication"
      value = "on"
    }

    ip_configuration {
      # Without this, Cloud SQL allocates from any range on the connection,
      # including the ranges reserved for other services.
      allocated_ip_range = data.google_compute_global_address.cloudsql_ip_range.name
      ipv4_enabled       = false
      private_network    = data.google_compute_network.cluster.id
    }
  }
}

resource "google_sql_database" "ate" {
  deletion_policy = "ABANDON"
  instance        = google_sql_database_instance.ate.name
  name            = "atepg"
  project         = local.ate_cloudsql_project_id
}

resource "google_sql_user" "ate_iam_user" {
  depends_on = [
    google_project_iam_member.ate_api_server_cloudsql_instance_user,
  ]

  deletion_policy = "ABANDON"
  instance        = google_sql_database_instance.ate.name
  name            = local.ate_db_iam_user
  project         = local.ate_cloudsql_project_id
  type            = "CLOUD_IAM_SERVICE_ACCOUNT"
}

resource "tls_private_key" "postgres_password" {
  algorithm = "ED25519"
}

# ABANDON because the postgres user owns grants created by the postgres-role-init
# init container, which makes the API refuse to drop it. The user is removed
# together with the instance.
resource "google_sql_user" "postgres" {
  deletion_policy = "ABANDON"
  instance        = google_sql_database_instance.ate.name
  name            = "postgres"
  password        = local.ate_postgres_password
  project         = local.ate_cloudsql_project_id
}
