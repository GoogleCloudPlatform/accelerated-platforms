#!/usr/bin/env bash

# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
set -o errexit
set -o nounset
set -o pipefail

MY_PATH="$(
  cd "$(dirname "$0")" >/dev/null 2>&1
  pwd -P
)"

source "${MY_PATH}/../../terraform/_shared_config/scripts/set_environment_variables.sh"

TF_DIR="${MY_PATH}/../../examples/llmd-tiered-torchtpu-fallback/terraform"
tf_out() {
  if command -v terraform >/dev/null 2>&1 && [ -f "${TF_DIR}/terraform.tfstate" ]; then
    terraform -chdir="${TF_DIR}" output -raw "$1" 2>/dev/null || true
  fi
}

TF_INTERNAL_GW_IP="$(tf_out internal_gateway_ip)"
TF_EXT_ADDR_NAME="$(tf_out external_gateway_address_name)"
TF_EXT_CERT_NAME="$(tf_out external_gateway_ssl_cert_name)"
TF_EXT_HOSTNAME="$(tf_out external_gateway_hostname)"
TF_PALLAS_BUCKET="$(tf_out pallas_cache_bucket_name)"
TF_VLLM_SNAPS_BUCKET="$(tf_out vllm_snapshots_bucket_name)"
TF_AGENT_SNAPS_BUCKET="$(tf_out agent_snapshots_bucket_name)"

export ira_tiered_kubernetes_namespace_name="${ira_tiered_kubernetes_namespace_name:-llm-inference}"
export ira_tiered_kubernetes_service_account_name="${ira_tiered_kubernetes_service_account_name:-llm-inference-sa}"
export ira_tiered_deepseek_model_id="${ira_tiered_deepseek_model_id:-deepseek-ai/DeepSeek-V4-Pro}"
export ira_tiered_gemma4_model_id="${ira_tiered_gemma4_model_id:-google/gemma-4-31b-it}"
export ira_tiered_inference_gateway_url="${ira_tiered_inference_gateway_url:-http://${TF_INTERNAL_GW_IP:-10.128.0.16}}"
export ira_tiered_gemini_decisions_api_url="${ira_tiered_gemini_decisions_api_url:-}"
export ira_tiered_external_gateway_address_name="${ira_tiered_external_gateway_address_name:-${TF_EXT_ADDR_NAME:-${cluster_name}-router-ip}}"
export ira_tiered_external_gateway_ssl_cert_name="${ira_tiered_external_gateway_ssl_cert_name:-${TF_EXT_CERT_NAME:-${cluster_name}-router-cert}}"
export ira_tiered_external_gateway_hostname="${ira_tiered_external_gateway_hostname:-${TF_EXT_HOSTNAME:-llm-router.${cluster_name}.endpoints.${cluster_project_id}.cloud.goog}}"

envsubst <"${MY_PATH}/base/templates/deployment.tpl.env" | sponge "${MY_PATH}/base/deployment.env"

export ira_tiered_model_bucket_name="${ira_tiered_model_bucket_name:-${huggingface_hub_models_bucket_name}}"
export ira_tiered_pallas_bucket_name="${ira_tiered_pallas_bucket_name:-${TF_PALLAS_BUCKET:-${cluster_project_id}-${cluster_name}-pallas-cache}}"
export ira_tiered_vllm_snapshots_bucket_name="${ira_tiered_vllm_snapshots_bucket_name:-${TF_VLLM_SNAPS_BUCKET:-${cluster_project_id}-${cluster_name}-vllm-snapshots}}"
export ira_tiered_agent_snapshots_bucket_name="${ira_tiered_agent_snapshots_bucket_name:-${TF_AGENT_SNAPS_BUCKET:-${cluster_project_id}-${cluster_name}-agent-snapshots}}"

cat >"${MY_PATH}/../../examples/llmd-tiered-torchtpu-fallback/runtime.env" <<EOF
MODEL_BUCKET_NAME=${ira_tiered_model_bucket_name}
PALLAS_CACHE_BUCKET_NAME=${ira_tiered_pallas_bucket_name}
VLLM_SNAPSHOTS_BUCKET_NAME=${ira_tiered_vllm_snapshots_bucket_name}
EOF

if [ -n "${huggingface_secret_manager_project_id:-}" ] && [ -n "${huggingface_hub_access_token_read_secret_manager_secret_name:-}" ]; then
  cat >"${MY_PATH}/../../examples/llmd-tiered-torchtpu-fallback/hf-token-secrets.yaml" <<EOF
# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
- resourceName: "projects/${huggingface_secret_manager_project_id}/secrets/${huggingface_hub_access_token_read_secret_manager_secret_name}/versions/latest"
  path: "token"
- resourceName: "projects/${huggingface_secret_manager_project_id}/secrets/${huggingface_hub_access_token_read_secret_manager_secret_name}/versions/latest"
  path: "HF_TOKEN"
EOF
fi

cat >"${MY_PATH}/../../../agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation/namespace.env" <<EOF
AGENT_SUBSTRATE_NAMESPACE=${ira_agent_substrate_namespace_name:-agent-substrate}
AGENT_SNAPSHOTS_BUCKET=${ira_tiered_agent_snapshots_bucket_name}
EOF
