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

# Private services access
#
# A VPC network has a single servicenetworking.googleapis.com connection, and
# every reserved range that producer services allocate from is listed on it.
# The connection is owned here so that workloads that need a range (Cloud SQL
# for Agent Substrate, Managed Lustre) do not overwrite each other's ranges.

locals {
  private_services_access_enabled = length(local.private_services_access_ranges) > 0
  private_services_access_ranges = merge(
    var.network_cluster_private_services_access_cloudsql_enabled ? {
      cloudsql = {
        name          = local.network_cluster_private_services_access_cloudsql_range_name
        prefix_length = 16
      }
    } : {},
    var.network_cluster_private_services_access_lustre_enabled ? {
      lustre = {
        name          = local.network_cluster_private_services_access_lustre_range_name
        prefix_length = 20
      }
    } : {},
  )
}

resource "google_project_service" "servicenetworking_googleapis_com" {
  for_each = toset(local.private_services_access_enabled ? ["managed"] : [])

  disable_dependent_services = false
  disable_on_destroy         = false
  project                    = data.google_project.cluster.project_id
  service                    = "servicenetworking.googleapis.com"
}

# Wait for GCP internal caches to propagate API enablement.
resource "time_sleep" "wait_for_servicenetworking_api_enablement" {
  for_each = google_project_service.servicenetworking_googleapis_com

  create_duration = "60s"

  triggers = {
    service = each.value.id
  }
}

resource "google_compute_global_address" "private_services_access" {
  for_each = local.private_services_access_ranges

  address_type  = "INTERNAL"
  name          = each.value.name
  network       = data.google_compute_network.vpc.id
  prefix_length = each.value.prefix_length
  project       = google_project_service.compute_googleapis_com.project
  purpose       = "VPC_PEERING"
}

# REMOVE_PEERING removes the VPC peering on destroy when the API refuses to
# delete the connection, so that it does not block the deletion of the network.
# The workloads that use the connection must be destroyed first.
resource "google_service_networking_connection" "private_services_access" {
  depends_on = [
    time_sleep.wait_for_servicenetworking_api_enablement,
  ]

  for_each = toset(local.private_services_access_enabled ? ["managed"] : [])

  deletion_policy         = "REMOVE_PEERING"
  network                 = data.google_compute_network.vpc.id
  reserved_peering_ranges = sort([for range in google_compute_global_address.private_services_access : range.name])
  service                 = "servicenetworking.googleapis.com"
}
