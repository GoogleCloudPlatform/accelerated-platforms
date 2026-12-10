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

resource "google_compute_managed_ssl_certificate" "external_router" {
  depends_on = [
    google_project_service.cluster["certificatemanager.googleapis.com"],
  ]

  name    = local.external_ssl_certificate_name
  project = data.google_project.cluster.project_id

  managed {
    domains = [
      local.external_endpoint,
    ]
  }
}

resource "google_compute_global_address" "external_router_https" {
  name    = local.external_gateway_address_name
  project = data.google_project.cluster.project_id
}

resource "google_endpoints_service" "external_router" {
  depends_on = [
    google_project_service.cluster["endpoints.googleapis.com"],
    google_project_service.cluster["servicemanagement.googleapis.com"],
  ]

  openapi_config = templatefile(
    "${path.module}/templates/openapi/endpoint.tftpl.yaml",
    {
      endpoint   = local.external_endpoint
      ip_address = google_compute_global_address.external_router_https.address
    }
  )
  project      = data.google_project.cluster.project_id
  service_name = local.external_endpoint
}

resource "google_iap_web_type_compute_iam_member" "iap_domain_accessor" {
  depends_on = [
    google_project_service.cluster["iap.googleapis.com"],
  ]

  member  = "domain:${var.iap_domain}"
  project = data.google_project.cluster.project_id
  role    = "roles/iap.httpsResourceAccessor"

  condition {
    description = "Restrict IAP access to the tiered LLM router hostname."
    expression  = "request.host == \"${local.external_endpoint}\""
    title       = "tiered_llm_router_host"
  }
}
