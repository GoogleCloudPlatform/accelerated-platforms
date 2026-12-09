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

resource "local_file" "antigravity_actor_yaml" {
  content = templatefile(
    "${path.module}/templates/agent/antigravity-actor.tftpl.yaml",
    {
      agent_namespace       = var.agent_substrate_namespace
      inference_gateway_ip  = local.internal_gateway_ip
      inference_namespace   = var.inference_namespace
      replicas              = var.antigravity_actor_replicas
      router_service_name   = local.router_service_name
      router_service_port   = local.router_service_port
      worktree_storage_size = var.antigravity_worktree_storage_size
    }
  )
  filename = "${local.agent_manifests_directory}/antigravity-actor.yaml"
}

module "kubectl_apply_antigravity_actor" {
  depends_on = [
    local_file.antigravity_actor_yaml,
    module.kubectl_apply_adaptive_router,
    module.kubectl_apply_agent_base,
  ]

  source = "../../../../../modules/kubectl_apply"

  kubeconfig_file             = data.local_file.kubeconfig.filename
  manifest                    = local.agent_manifests_directory
  manifest_includes_namespace = true
}
