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

resource "terraform_data" "render_serving_stack" {
  depends_on = [
    google_compute_address.internal_gateway,
    google_secret_manager_secret_iam_member.llm_serving_hf_token,
    google_service_account_iam_member.llm_serving_wif,
    google_storage_bucket_iam_member.gke_agent_vllm_snapshots,
    google_storage_bucket_iam_member.llm_serving_hf_models,
    google_storage_bucket_iam_member.llm_serving_pallas_cache,
    google_storage_bucket_iam_member.llm_serving_vllm_snapshots,
  ]

  triggers_replace = {
    deepseek_model_id  = var.deepseek_model_id
    gemma4_model_id    = var.gemma4_model_id
    gsa_email          = google_service_account.llm_serving.email
    hf_models_bucket   = local.huggingface_hub_models_bucket_name
    hf_secret_name     = local.huggingface_hub_access_token_read_secret_manager_secret_name
    hf_secret_project  = local.huggingface_secret_manager_project_id
    namespace          = var.inference_namespace
    pallas_bucket      = google_storage_bucket.pallas_cache.name
    vllm_snaps_bucket  = google_storage_bucket.vllm_snapshots.name
    kustomization_hash = filesha256("${path.module}/../kustomization.yaml")
  }

  provisioner "local-exec" {
    command     = <<-EOT
      mkdir -p "${local.serving_manifests_directory}"
      kubectl kustomize "${path.module}/.." | sed \
        -e "s|PROJECT_ID-llm-model-weights|${local.huggingface_hub_models_bucket_name}|g" \
        -e "s|PROJECT_ID-torchtpu-pallas-cache|${google_storage_bucket.pallas_cache.name}|g" \
        -e "s|PROJECT_ID-llm-pod-snapshots|${google_storage_bucket.vllm_snapshots.name}|g" \
        -e "s|llm-inference@PROJECT_ID.iam.gserviceaccount.com|${google_service_account.llm_serving.email}|g" \
        -e "s|projects/PROJECT_ID/secrets/hf-token/versions/latest|projects/${local.huggingface_secret_manager_project_id}/secrets/${local.huggingface_hub_access_token_read_secret_manager_secret_name}/versions/latest|g" \
        -e "s|llm-tiered-inference-gateway-ip|${google_compute_address.internal_gateway.name}|g" \
        > "${local.serving_manifests_directory}/serving.yaml"
    EOT
    interpreter = ["bash", "-c"]
  }
}

module "kubectl_apply_serving_stack" {
  depends_on = [
    terraform_data.render_serving_stack,
  ]

  source = "../../../../../modules/kubectl_apply"

  kubeconfig_file             = data.local_file.kubeconfig.filename
  manifest                    = local.serving_manifests_directory
  manifest_includes_namespace = true
}

resource "terraform_data" "render_agent_base" {
  depends_on = [
    google_storage_bucket_iam_member.gke_agent_agent_snapshots,
  ]

  triggers_replace = {
    agent_namespace    = var.agent_substrate_namespace
    agent_snaps_bucket = google_storage_bucket.agent_snapshots.name
  }

  provisioner "local-exec" {
    command     = <<-EOT
      mkdir -p "${local.agent_base_manifests_directory}"
      python3 -c '
import subprocess, yaml
raw = subprocess.check_output(
    ["kubectl", "kustomize", "${local.agent_substrate_source_dir}"],
    text=True,
).replace("PROJECT_ID-agent-substrate-snapshots", "${google_storage_bucket.agent_snapshots.name}")
docs = [d for d in yaml.safe_load_all(raw) if d and d.get("kind") != "CiliumNetworkPolicy"]
with open("${local.agent_base_manifests_directory}/agent-base.yaml", "w") as out:
    yaml.safe_dump_all(docs, out, sort_keys=False)
'
    EOT
    interpreter = ["bash", "-c"]
  }
}

module "kubectl_apply_agent_base" {
  depends_on = [
    terraform_data.render_agent_base,
  ]

  source = "../../../../../modules/kubectl_apply"

  kubeconfig_file             = data.local_file.kubeconfig.filename
  manifest                    = local.agent_base_manifests_directory
  manifest_includes_namespace = true
}
