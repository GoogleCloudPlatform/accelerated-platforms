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

data "google_compute_network" "vpc" {
  name    = local.network_cluster_network_name
  project = data.google_project.cluster.project_id
}

# The private services access connection and the Lustre reserved range are
# managed by the networking terraservice, because a VPC network has a single
# servicenetworking.googleapis.com connection that is shared with other
# workloads.
data "google_compute_global_address" "lustre_ip_range" {
  name    = local.network_cluster_private_services_access_lustre_range_name
  project = data.google_project.cluster.project_id

  lifecycle {
    precondition {
      condition     = var.network_cluster_private_services_access_lustre_enabled
      error_message = "The lustre workload requires private services access for Managed Lustre. Set network_cluster_private_services_access_lustre_enabled to true and apply the networking terraservice first."
    }
  }
}

# The range and the connection used to be managed here. They are removed from
# the state without being destroyed, because Lustre instances may be using
# them. Import them in the networking terraservice, see README.md.
removed {
  from = google_compute_global_address.lustre_ip_range

  lifecycle {
    destroy = false
  }
}

removed {
  from = google_service_networking_connection.lustre_peering

  lifecycle {
    destroy = false
  }
}

# Create a firewall rule to allow Lustre traffic from the peering range.
resource "google_compute_firewall" "allow_lustre" {
  project = data.google_project.cluster.project_id
  name    = "${local.unique_identifier_prefix}-allow-lustre"
  network = data.google_compute_network.vpc.name

  allow {
    protocol = "tcp"
    ports    = ["988", "6988"]
  }

  source_ranges = ["${data.google_compute_global_address.lustre_ip_range.address}/${data.google_compute_global_address.lustre_ip_range.prefix_length}"]
}
