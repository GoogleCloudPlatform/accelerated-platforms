#!/usr/bin/env bash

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
set -o errexit
set -o nounset
set -o pipefail

start_timestamp=$(date +%s)

MY_PATH="$(
  cd "$(dirname "$0")" >/dev/null 2>&1
  pwd -P
)"

export ACP_REPO_DIR="$(realpath "${MY_PATH}/../../../../../../../")"
export ACP_PLATFORM_BASE_DIR="${ACP_REPO_DIR}/platforms/gke/base"
export ACP_PLATFORM_USE_CASE_DIR="${ACP_PLATFORM_BASE_DIR}/use-cases/inference-ref-arch"
export TF_PLUGIN_CACHE_DIR="${ACP_REPO_DIR}/.terraform.d/plugin-cache"
export TF_VAR_cluster_addons_pod_snapshot_enabled="true"

# 1. Deploy Inference Reference Architecture (GKE Autopilot)
"${ACP_PLATFORM_USE_CASE_DIR}/terraform/deploy-ap.sh"

# 2. Deploy Tiered LLM Serving GCP infrastructure
cd "${MY_PATH}/terraform"
rm -rf .terraform/
terraform init
terraform plan -input=false -out=tfplan
terraform apply -input=false tfplan
rm -f tfplan

# 3. Export Terraform outputs and render Kustomize env/config files
export INFERENCE_KUBERNETES_NAMESPACE="$(terraform output -raw inference_namespace)"
export INFERENCE_KUBERNETES_SERVICE_ACCOUNT="llm-inference-sa"
export AGENT_SUBSTRATE_NAMESPACE="$(terraform output -raw agent_substrate_namespace)"
export REASONING_MODEL="$(terraform output -raw reasoning_model)"
export FAST_MODEL="$(terraform output -raw fast_model)"
export INTERNAL_GATEWAY_IP="$(terraform output -raw internal_gateway_ip)"
export INFERENCE_GATEWAY_URL="$(terraform output -raw internal_gateway_url)"
export GEMINI_DECISIONS_API_URL="$(terraform output -raw gemini_decisions_api_url)"
export EXTERNAL_GATEWAY_ADDRESS_NAME="$(terraform output -raw external_gateway_address_name)"
export EXTERNAL_GATEWAY_SSL_CERT_NAME="$(terraform output -raw external_ssl_certificate_name)"
export EXTERNAL_GATEWAY_HOSTNAME="$(terraform output -raw external_router_hostname)"
export PALLAS_CACHE_BUCKET_NAME="$(terraform output -raw pallas_cache_bucket_name)"
export VLLM_SNAPSHOTS_BUCKET_NAME="$(terraform output -raw vllm_snapshots_bucket_name)"
export AGENT_SNAPSHOTS_BUCKET="$(terraform output -raw agent_snapshots_bucket_name)"

"${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/tiered-llm-serving/configure_deployment.sh"

# 4. Apply serving stack, Adaptive Model Router, External Gateway, and Agent placeholder
kubectl apply -k "${MY_PATH}"
kubectl apply -k "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/tiered-llm-serving/adaptive-model-router"
kubectl apply -k "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/tiered-llm-serving/external-gateway"
kubectl apply -k "${ACP_PLATFORM_BASE_DIR}/use-cases/agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation"

end_timestamp=$(date +%s)
total_runtime_value=$((end_timestamp - start_timestamp))
echo "Tiered LLM serving deploy total runtime: $(date -d@"${total_runtime_value}" -u +%H:%M:%S)"
