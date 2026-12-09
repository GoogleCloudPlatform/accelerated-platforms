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

resource "local_file" "adaptive_model_router_yaml" {
  content = templatefile(
    "${path.module}/templates/router/adaptive-model-router.tftpl.yaml",
    {
      deepseek_model_id        = var.deepseek_model_id
      gemini_decisions_api_url = var.gemini_decisions_api_url
      gemma4_model_id          = var.gemma4_model_id
      inference_gateway_url    = "http://${local.internal_gateway_ip}"
      namespace                = var.inference_namespace
      replicas                 = var.router_replicas
      router_code              = file("${path.module}/templates/router/router.py")
      service_name             = local.router_service_name
      service_port             = local.router_service_port
    }
  )
  filename = "${local.router_manifests_directory}/adaptive-model-router.yaml"
}

module "kubectl_apply_adaptive_router" {
  depends_on = [
    local_file.adaptive_model_router_yaml,
    module.kubectl_apply_serving_stack,
  ]

  source = "../../../../../modules/kubectl_apply"

  kubeconfig_file             = data.local_file.kubeconfig.filename
  manifest                    = local.router_manifests_directory
  manifest_includes_namespace = true
}
