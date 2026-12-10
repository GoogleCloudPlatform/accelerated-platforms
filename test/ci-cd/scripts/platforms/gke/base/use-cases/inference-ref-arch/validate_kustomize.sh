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

source /workspace/build.env
if [ "${DEBUG,,}" == "true" ]; then
  set -o xtrace
fi

STEP_ID=${1}

exit_handler() {
  exit_code=$?

  if [ ${exit_code} -ne 0 ]; then
    echo "${STEP_ID}" >>/workspace/build-failed.lock
  fi

  exit 0
}
trap exit_handler EXIT

set --

export HF_MODEL_ID="google/gemma-3-27b-it"

source "${ACP_PLATFORM_BASE_DIR}/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"

"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/configure_huggingface.sh"

export ACCELERATOR_TYPE="l4"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/async-inference-gpu/async-load-generator/configure_load_generator.sh"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/async-inference-gpu/async-pubsub-subscriber/configure_pubsub_subscriber.sh"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/async-inference-gpu/vllm/configure_vllm.sh"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm/configure_vllm.sh"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-auto-tuning/configure_vllm.sh"

# Validate diffusers kustomize
export HF_MODEL_ID="black-forest-labs/flux.1-schnell"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/diffusers/configure_diffusers.sh"
export HF_MODEL_ID="black-forest-labs/flux.2-klein-4b"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/diffusers/configure_diffusers.sh"

export ACCELERATOR_TYPE="v5e"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-tpu/max-diffusion/configure_max_diffusion.sh"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-tpu/vllm/configure_vllm.sh"

# Validate inference-perf kustomize
export ACCELERATOR_TYPE="rtx-pro-6000"
export ACCELERATOR="GPU"
export APP_LABEL="vllm-rtx-pro-6000-gemma-3-27b-it"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/inference-perf-bench/vllm/configure_benchmark.sh"
export APP_LABEL="vllm-rtx-pro-6000-gemma-3-27b-it-sd-ngram"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/inference-perf-bench/vllm-spec-decoding/sd-ngram/configure_benchmark.sh"
export APP_LABEL="vllm-rtx-pro-6000-gemma-3-27b-it-sd-eagle"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/inference-perf-bench/vllm-spec-decoding/sd-eagle/configure_benchmark.sh"
export APP_LABEL="vllm-rtx-pro-6000-qwen3-6-35b-a3b-sd-mtp"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/inference-perf-bench/vllm-spec-decoding/sd-mtp/configure_benchmark.sh"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-spec-decoding/configure_vllm_spec_decoding.sh"

# Validate k6-benchmark kustomize
export ACCELERATOR_TYPE="l4"
export HF_MODEL_NAME="HF_MODEL_NAME"
export K6_REQUEST_BATCH_SIZE=1
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/k6-benchmark/configure_deployment.sh"

# Validate offline-batch-inference-gpu kustomize
export ACCELERATOR_TYPE="rtx-pro-6000"
export HF_MODEL_ID="meta-llama/Llama-3.3-70B-Instruct"
source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/offline-batch-inference-gpu/configure_jobset.sh"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/offline-batch-inference-gpu/offline-batch-dataset-downloader/configure_dataset_downloader.sh"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/offline-batch-inference-gpu/offline-batch-worker/configure_worker.sh"

# This section deals with validating kustomize for llm deployment. It is slightly different because it exists `examples` directory and not under the `terraform`directory.
# HF_MODEL_ID and ACCELERATOR_TYPE for llmd deployment are derived from llm_model_id and llm_accelerator_type variables respectively when the env variable file is sourced.
# If we do not set llm_model_id and llm_accelerator_type below, HF_MODEL_ID and ACCELERATOR_TYPE will be set to the default values of these variables respectively.
export llmd_model_id="google/gemma-3-27b-it"
export llmd_accelerator_type="l4"
source "${ACP_PLATFORM_BASE_DIR}/use-cases/inference-ref-arch/examples/llmd/_shared_config/scripts/set_environment_variables.sh"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/llmd/vllm/configure_vllm.sh"

# Validate vllm-native-cache-offloading kustomize
export ACCELERATOR_TYPE="rtx-pro-6000"
export HF_MODEL_ID="qwen/qwen3-32b"
source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-native-cache-offloading/single-tier/configure_vllm.sh"

# Validate vllm-runai kustomize
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-runai/configure_vllm_runai.sh"

# Validate vllm-podsnapshot-fast-restore kustomize
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-podsnapshot-fast-restore/configure_vllm_podsnapshot.sh"

# Validate trtllm and dynamo-trtllm kustomize
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/trtllm/configure_trtllm.sh"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/dynamo-trtllm/configure_dynamo_trtllm.sh"

# Validate tiered-llm-serving kustomize
export INFERENCE_KUBERNETES_NAMESPACE="llm-inference"
export INFERENCE_KUBERNETES_SERVICE_ACCOUNT="llm-inference-sa"
export AGENT_SUBSTRATE_NAMESPACE="agent-substrate"
export REASONING_MODEL="deepseek-ai/DeepSeek-V4-Pro"
export FAST_MODEL="google/gemma-4-31b-it"
export INTERNAL_GATEWAY_IP="10.128.0.16"
export INFERENCE_GATEWAY_URL="http://${INTERNAL_GATEWAY_IP}"
export PROXY_SUBNET_CIDR="10.128.16.0/23"
export GEMINI_DECISIONS_API_URL=""
export EXTERNAL_GATEWAY_ADDRESS_NAME="${cluster_name}-router-ip"
export EXTERNAL_GATEWAY_SSL_CERT_NAME="${cluster_name}-router-cert"
export EXTERNAL_GATEWAY_HOSTNAME="llm-router.${cluster_name}.endpoints.${cluster_project_id}.cloud.goog"
export PALLAS_CACHE_BUCKET_NAME="${cluster_project_id}-${cluster_name}-pallas-cache"
export VLLM_SNAPSHOTS_BUCKET_NAME="${cluster_project_id}-${cluster_name}-vllm-snapshots"
export AGENT_SNAPSHOTS_BUCKET="${cluster_project_id}-${cluster_name}-agent-snapshots"
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/tiered-llm-serving/configure_deployment.sh"


validate_kustomize_dir() {
  local kustomize_directory_path="${1}"
  local rendered_kubernetes_manifests_file_path="/tmp/rendered-kustomize.yaml"

  # Basic validation:
  # - Render manifests with Kustomize
  # - Validate manifests with kubectl-validate
  kubectl kustomize "${kustomize_directory_path}" | tee "${rendered_kubernetes_manifests_file_path}"
  kubectl validate \
    --local-crds="${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-podsnapshot-fast-restore/crds" \
    "${rendered_kubernetes_manifests_file_path}"
}

find "${ACP_PLATFORM_BASE_DIR}/use-cases/inference-ref-arch/kubernetes-manifests" -name "kustomization.yaml" -print0 | while read -d $'\0' file; do
  # Components only render as part of the overlays that include them.
  if grep -q '^kind:[[:space:]]*Component' "${file}"; then
    continue
  fi
  validate_kustomize_dir "$(dirname "${file}")"
done

# Validate tiered-llm-serving example and agent-substrate-isolation kustomizations
validate_kustomize_dir "${ACP_PLATFORM_BASE_DIR}/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback"
validate_kustomize_dir "${ACP_PLATFORM_BASE_DIR}/use-cases/agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation"
