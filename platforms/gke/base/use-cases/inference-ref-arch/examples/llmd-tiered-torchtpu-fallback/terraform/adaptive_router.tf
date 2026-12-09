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

resource "terraform_data" "render_adaptive_router" {
  depends_on = [
    google_compute_address.internal_gateway,
  ]

  triggers_replace = {
    deepseek_model_id        = var.deepseek_model_id
    gemini_decisions_api_url = var.gemini_decisions_api_url
    gemma4_model_id          = var.gemma4_model_id
    inference_gateway_ip     = local.internal_gateway_ip
    namespace                = var.inference_namespace
    replicas                 = var.router_replicas
    router_hash              = filesha256("${local.router_source_dir}/router.py")
  }

  provisioner "local-exec" {
    command     = <<-EOT
      mkdir -p "${local.router_manifests_directory}"
      OVERLAY_DIR="$(mktemp -d)"
      trap 'rm -rf "$OVERLAY_DIR"' EXIT
      cat > "$OVERLAY_DIR/deployment.env" <<EOF
INFERENCE_KUBERNETES_NAMESPACE=${var.inference_namespace}
DEEPSEEK_MODEL_ID=${var.deepseek_model_id}
GEMMA4_MODEL_ID=${var.gemma4_model_id}
INFERENCE_GATEWAY_URL=http://${local.internal_gateway_ip}
GEMINI_DECISIONS_API_URL=${var.gemini_decisions_api_url}
EOF
      cat > "$OVERLAY_DIR/kustomization.yaml" <<'EOF'
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ROUTER_DIR
configMapGenerator:
  - name: tiered-deployment
    behavior: merge
    envs:
      - deployment.env
    options:
      disableNameSuffixHash: true
replicas:
  - name: adaptive-model-router
    count: REPLICAS_COUNT
EOF
      sed -i \
        -e "s|ROUTER_DIR|$(realpath "${local.router_source_dir}")|g" \
        -e "s|REPLICAS_COUNT|${var.router_replicas}|g" \
        "$OVERLAY_DIR/kustomization.yaml"
      kubectl kustomize --load-restrictor=LoadRestrictionsNone "$OVERLAY_DIR" \
        > "${local.router_manifests_directory}/adaptive-model-router.yaml"
    EOT
    interpreter = ["bash", "-c"]
  }
}

module "kubectl_apply_adaptive_router" {
  depends_on = [
    terraform_data.render_adaptive_router,
    module.kubectl_apply_serving_stack,
  ]

  source = "../../../../../modules/kubectl_apply"

  kubeconfig_file             = data.local_file.kubeconfig.filename
  manifest                    = local.router_manifests_directory
  manifest_includes_namespace = true
}
