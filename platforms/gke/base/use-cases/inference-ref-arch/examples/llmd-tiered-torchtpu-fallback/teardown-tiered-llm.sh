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
export ACP_TEARDOWN_CORE_PLATFORM="${ACP_TEARDOWN_CORE_PLATFORM:-true}"

# 1. Delete Kubernetes resources first so Gateways release reserved IPs and TLS certs
# (expects the Kustomize env/config files generated via configure_deployment.sh per the README)
kubectl delete -k "${ACP_PLATFORM_BASE_DIR}/use-cases/agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation" --ignore-not-found=true
kubectl delete -k "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/tiered-llm-serving/external-gateway" --ignore-not-found=true
kubectl delete -k "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/tiered-llm-serving/adaptive-model-router" --ignore-not-found=true
kubectl delete -k "${MY_PATH}" --ignore-not-found=true

# 2. Destroy Tiered LLM Serving GCP infrastructure
cd "${MY_PATH}/terraform"
rm -rf .terraform/
terraform init
terraform destroy -auto-approve
rm -rf .terraform/ terraform.tfstate*

# 3. Tear down Inference Reference Architecture if requested
if [ "${ACP_TEARDOWN_CORE_PLATFORM}" = "true" ]; then
  "${ACP_PLATFORM_USE_CASE_DIR}/terraform/teardown-ap.sh"
else
  echo "Skipping core platform teardown."
fi

end_timestamp=$(date +%s)
total_runtime_value=$((end_timestamp - start_timestamp))
echo "Tiered LLM serving teardown total runtime: $(date -d@"${total_runtime_value}" -u +%H:%M:%S)"
