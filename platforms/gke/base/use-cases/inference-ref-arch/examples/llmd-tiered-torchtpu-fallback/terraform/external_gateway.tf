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

resource "terraform_data" "render_external_gateway" {
  depends_on = [
    google_compute_global_address.external_router_https,
    google_compute_managed_ssl_certificate.external_router,
    google_endpoints_service.external_router,
  ]

  triggers_replace = {
    address_name         = google_compute_global_address.external_router_https.name
    hostname             = local.external_endpoint
    namespace            = var.inference_namespace
    ssl_certificate_name = google_compute_managed_ssl_certificate.external_router.name
  }

  provisioner "local-exec" {
    command     = <<-EOT
      mkdir -p "${local.external_gateway_manifests_directory}"
      OVERLAY_DIR="$(mktemp -d)"
      trap 'rm -rf "$OVERLAY_DIR"' EXIT
      cat > "$OVERLAY_DIR/deployment.env" <<EOF
INFERENCE_KUBERNETES_NAMESPACE=${var.inference_namespace}
EXTERNAL_GATEWAY_ADDRESS_NAME=${google_compute_global_address.external_router_https.name}
EXTERNAL_GATEWAY_SSL_CERT_NAME=${google_compute_managed_ssl_certificate.external_router.name}
EXTERNAL_GATEWAY_HOSTNAME=${local.external_endpoint}
EOF
      cat > "$OVERLAY_DIR/kustomization.yaml" <<'EOF'
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - EXT_GW_DIR
configMapGenerator:
  - name: tiered-deployment
    behavior: merge
    envs:
      - deployment.env
    options:
      disableNameSuffixHash: true
EOF
      sed -i "s|EXT_GW_DIR|$(realpath "${local.external_gateway_source_dir}")|g" "$OVERLAY_DIR/kustomization.yaml"
      kubectl kustomize --load-restrictor=LoadRestrictionsNone "$OVERLAY_DIR" \
        > "${local.external_gateway_manifests_directory}/external-gateway.yaml"
    EOT
    interpreter = ["bash", "-c"]
  }
}

module "kubectl_apply_external_gateway" {
  depends_on = [
    terraform_data.render_external_gateway,
    module.kubectl_apply_adaptive_router,
  ]

  source = "../../../../../modules/kubectl_apply"

  kubeconfig_file             = data.local_file.kubeconfig.filename
  manifest                    = local.external_gateway_manifests_directory
  manifest_includes_namespace = true
}

module "kubectl_wait_for_external_gateway" {
  depends_on = [
    module.kubectl_apply_external_gateway,
  ]

  source = "../../../../../modules/kubectl_wait"

  for             = "jsonpath={.status.conditions[?(@.type==\"networking.gke.io/GatewayHealthy\")].status}=True"
  kubeconfig_file = data.local_file.kubeconfig.filename
  namespace       = var.inference_namespace
  resource        = "gateway/${local.external_gateway_name}"
  timeout         = "600s"
  wait_for_create = true
}

data "kubernetes_resources" "external_gateway" {
  depends_on = [
    module.kubectl_wait_for_external_gateway,
  ]

  api_version    = "gateway.networking.k8s.io/v1"
  field_selector = "metadata.name==${local.external_gateway_name}"
  kind           = "Gateway"
  namespace      = var.inference_namespace
}

resource "google_iap_web_backend_service_iam_member" "iap_domain_accessor" {
  depends_on = [
    google_project_service.cluster["iap.googleapis.com"],
  ]

  member  = "domain:${var.iap_domain}"
  project = local.cluster_project_id
  role    = "roles/iap.httpsResourceAccessor"
  web_backend_service = basename(
    one(
      [
        for backend in split(", ", data.kubernetes_resources.external_gateway.objects[0].metadata.annotations["networking.gke.io/backend-services"]) : backend
        if can(regex(local.router_backend_service_regex, backend))
      ]
    )
  )
}
