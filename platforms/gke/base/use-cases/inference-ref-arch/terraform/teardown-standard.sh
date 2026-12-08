#!/usr/bin/env bash

# Copyright 2025 Google LLC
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

start_timestamp=$(date +%s)

MY_PATH="$(
  cd "$(dirname "$0")" >/dev/null 2>&1
  pwd -P
)"

# Set repository values
export ACP_REPO_DIR="$(realpath ${MY_PATH}/../../../../../../)"
export ACP_PLATFORM_BASE_DIR="${ACP_REPO_DIR}/platforms/gke/base"
export ACP_PLATFORM_CORE_DIR="${ACP_PLATFORM_BASE_DIR}/core"
export ACP_PLATFORM_USE_CASE_DIR="${ACP_PLATFORM_BASE_DIR}/use-cases/inference-ref-arch"

# Enable Terraform plugin caching and specifies location of the plugin cache directory
export TF_PLUGIN_CACHE_DIR="${ACP_REPO_DIR}/.terraform.d/plugin-cache"

# Set use-case specific values
export TF_VAR_cluster_addons_pod_snapshots_enabled="${TF_VAR_cluster_addons_pod_snapshots_enabled:-true}"
export TF_VAR_initialize_backend_use_case_name="inference-ref-arch/terraform"
export TF_VAR_resource_name_prefix="${TF_VAR_resource_name_prefix:-inf}"

# Set execution specific values
export ACP_TEARDOWN_CORE_PLATFORM=${ACP_TEARDOWN_CORE_PLATFORM:-"true"}
# Set to "false" to keep the shared configuration files in this checkout, for
# example when other platforms deployed from it are still running. See
# core/teardown.sh for details.
export ACP_TEARDOWN_RESET_CHECKOUT=${ACP_TEARDOWN_RESET_CHECKOUT:-"true"}

# shellcheck disable=SC1091
source "${ACP_PLATFORM_USE_CASE_DIR}/terraform/_shared_config/scripts/set_environment_variables.sh"

# shellcheck disable=SC2154
cd "${ACP_PLATFORM_CORE_DIR}/initialize" &&
  echo "Current directory: $(pwd)" &&
  sed -i "s/^\([[:blank:]]*bucket[[:blank:]]*=\).*$/\1 \"${terraform_bucket_name}\"/" "${ACP_PLATFORM_CORE_DIR}/initialize/backend.tf.bucket" &&
  cp backend.tf.bucket backend.tf &&
  rm -rf .terraform/ &&
  terraform init &&
  terraform plan -input=false -out=tfplan &&
  terraform apply -input=false tfplan || exit 1
rm tfplan

declare -a use_case_terraservices=(
  "initialize"
)
for terraservice in "${use_case_terraservices[@]}"; do
  cd "${ACP_PLATFORM_USE_CASE_DIR}/terraform/${terraservice}" &&
    echo "Current directory: $(pwd)" &&
    rm -rf .terraform/ &&
    terraform init &&
    terraform destroy -auto-approve || exit 1
  rm -rf .terraform/ \
    "terraform.tfstate"*
done

if [ "${ACP_TEARDOWN_CORE_PLATFORM}" = "true" ]; then
  # Destroy additional core services required by this use case
  declare -a CORE_TERRASERVICES_DESTROY=(
    "workloads/kueue"
    "workloads/priority_class"
    "workloads/lws"
    "workloads/jobset"
    "workloads/inference_gateway"
    "workloads/custom_metrics_adapter"
    "huggingface/hub_downloader"
    "huggingface/initialize"
    "cloudbuild/initialize"
  )
  CORE_TERRASERVICES_DESTROY="${CORE_TERRASERVICES_DESTROY[*]}" "${ACP_PLATFORM_CORE_DIR}/teardown.sh"

  # Destroy core platform with standard services
  "${ACP_PLATFORM_CORE_DIR}/teardown-standard.sh"
else
  echo "Skipping core platform teardown."
fi

rm -rf \
  "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/model-download/huggingface/downloader.env" \
  "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/model-download/huggingface/secretproviderclass-huggingface-tokens.yaml" \
  "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/online-inference-gpu/base/deployment.env" \
  "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/online-inference-gpu/diffusers/base/diffusers.env" \
  "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/online-inference-gpu/dynamo-trtllm/base/dynamo-trtllm.env" \
  "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/online-inference-gpu/trtllm/base/trtllm.env" \
  "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/online-inference-gpu/vllm-podsnapshot-fast-restore/base/vllm.env" \
  "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/online-inference-gpu/vllm-runai/base/vllm.env" \
  "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/online-inference-tpu/base/deployment.env"

if [ "${ACP_TEARDOWN_RESET_CHECKOUT}" = "true" ]; then
  git restore \
    "${ACP_PLATFORM_USE_CASE_DIR}/kubernetes-manifests/model-download/huggingface/kustomization.yaml" \
    "${ACP_PLATFORM_USE_CASE_DIR}/terraform/_shared_config"/*.auto.tfvars
fi

end_timestamp=$(date +%s)
total_runtime_value=$((end_timestamp - start_timestamp))
echo "inference-ref-arch teardown total runtime: $(date -d@${total_runtime_value} -u +%H:%M:%S)"
