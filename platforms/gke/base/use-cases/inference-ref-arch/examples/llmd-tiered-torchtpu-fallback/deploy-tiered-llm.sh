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
export TF_VAR_cluster_addons_pod_snapshots_enabled="true"

# 1. Deploy Inference Reference Architecture (GKE Autopilot)
"${ACP_PLATFORM_USE_CASE_DIR}/terraform/deploy-ap.sh"

# 2. Deploy Tiered LLM Serving GCP infrastructure
cd "${MY_PATH}/terraform"
rm -rf .terraform/
terraform init
terraform plan -input=false -out=tfplan
terraform apply -input=false tfplan
rm -f tfplan

end_timestamp=$(date +%s)
total_runtime_value=$((end_timestamp - start_timestamp))
echo "Tiered LLM serving infrastructure deploy total runtime: $(date -d@"${total_runtime_value}" -u +%H:%M:%S)"
echo "Next steps: follow docs/platforms/gke/base/use-cases/inference-ref-arch/tiered-llm-serving/README.md to export Terraform outputs, download models, run configure_deployment.sh, apply Kustomize manifests, and run deployment_test.sh."
