#!/usr/bin/env bash
#
# Copyright 2024 Google LLC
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

# Set repository values
ACP_REPO_DIR="$(realpath ${MY_PATH}/../../../../../../../)"
ACP_PLATFORM_BASE_DIR="${ACP_REPO_DIR}/platforms/gke/base"
ACP_PLATFORM_CORE_DIR="${ACP_PLATFORM_BASE_DIR}/core"

export TF_VAR_cluster_addons_pod_snapshots_enabled="${TF_VAR_cluster_addons_pod_snapshots_enabled:-true}"

declare -a CORE_TERRASERVICES_APPLY_ARRAY=(
  "networking"
  "container_cluster"
  # Disabled due to gke version role out
  #"container_node_pool"
  "cloudbuild/initialize"
  "gke_enterprise/fleet_membership"
  "gke_enterprise/policycontroller"
  "gke_enterprise/configmanagement/oci"
  "gke_enterprise/servicemesh"
  "workloads/cluster_credentials"
  "custom_compute_class"
  "huggingface/initialize"
  "nvidia/initialize"
  "workloads/auto_monitoring"
  "workloads/custom_metrics_adapter"
  "workloads/inference_gateway"
  "workloads/jobset"
  "workloads/kueue"
  "workloads/lws"
  "workloads/agent_sandbox"
  "workloads/priority_class"
  "workloads/pathways"
)
export CORE_TERRASERVICES_APPLY="${CORE_TERRASERVICES_APPLY_ARRAY[*]}"

if ! "${ACP_PLATFORM_CORE_DIR}/deploy.sh"; then
  echo "Retrying core/standard-full-deploy after transient failure..."
  sleep 15
  "${ACP_PLATFORM_CORE_DIR}/deploy.sh"
fi

if [[ "${TF_VAR_cluster_addons_pod_snapshots_enabled}" == "true" ]]; then
  # shellcheck disable=SC1091
  source "${ACP_PLATFORM_BASE_DIR}/_shared_config/scripts/set_environment_variables.sh"
  # shellcheck disable=SC2154
  enabled="$(gcloud container clusters describe "${cluster_name}" \
    --location="${cluster_region}" \
    --project="${cluster_project_id}" \
    --format="value(addonsConfig.podSnapshotConfig.enabled)")"
  if [[ "${enabled}" != "True" ]]; then
    echo "ERROR: Expected addonsConfig.podSnapshotConfig.enabled=True, got '${enabled}'"
    exit 1
  fi
  export KUBECONFIG="${ACP_PLATFORM_BASE_DIR}/kubernetes/kubeconfig/${cluster_project_id}-${cluster_name}"
  kubectl wait --for=condition=Established --timeout=120s \
    crd/podsnapshots.podsnapshot.gke.io \
    crd/podsnapshotpolicies.podsnapshot.gke.io \
    crd/podsnapshotstorageconfigs.podsnapshot.gke.io
fi

end_timestamp=$(date +%s)
total_runtime_value=$((end_timestamp - start_timestamp))
echo "Total runtime (core/standard-full-deploy): $(date -d@${total_runtime_value} -u +%H:%M:%S)"
