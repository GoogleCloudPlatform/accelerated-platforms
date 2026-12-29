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

if [ -f /workspace/build.env ]; then
  # shellcheck disable=SC1091
  source /workspace/build.env
fi
if [ "${DEBUG:-false}" == "true" ]; then
  set -o xtrace
fi

STEP_LABEL="${1:-Verify KubeRay monitoring}"
KUBERAY_NAMESPACE="${TF_VAR_kuberay_kubernetes_namespace:-kuberay-operator}"

PIDS=()

cleanup_and_record() {
  exit_code=$?

  for pid in "${PIDS[@]}"; do
    kill "${pid}" 2>/dev/null || true
  done

  if [ "${exit_code}" -ne 0 ] && [ -d /workspace ]; then
    echo "ERROR: ${STEP_LABEL} failed with exit code ${exit_code}" >&2
    echo "- ${STEP_LABEL}" >>/workspace/build-failed.lock
    exit 0
  fi

  exit "${exit_code}"
}
trap cleanup_and_record EXIT

KUBECONFIG_DIR="/workspace/platforms/gke/base/kubernetes/kubeconfig"
KUBECONFIG_FILE="$(find "${KUBECONFIG_DIR}" -maxdepth 1 -type f ! -name '.*' ! -name '*.lock' -size +0c | sort | awk 'NR == 1 { print }')"
if [ -z "${KUBECONFIG_FILE}" ]; then
  echo "ERROR: No non-empty kubeconfig file found in ${KUBECONFIG_DIR}" >&2
  ls -la "${KUBECONFIG_DIR}" >&2 || true
  exit 1
fi
echo "Using KUBECONFIG=${KUBECONFIG_FILE}"
export KUBECONFIG="${KUBECONFIG_FILE}"

echo "Waiting for KubeRay monitoring deployments in namespace '${KUBERAY_NAMESPACE}'..."
kubectl -n "${KUBERAY_NAMESPACE}" rollout status deployment/kuberay-gmp-frontend --timeout=300s
kubectl -n "${KUBERAY_NAMESPACE}" rollout status deployment/kuberay-grafana --timeout=300s

echo "Forwarding kuberay-gmp-frontend and kuberay-grafana services..."
kubectl -n "${KUBERAY_NAMESPACE}" port-forward svc/kuberay-gmp-frontend 19090:9090 >/tmp/pf-gmp.log 2>&1 &
PIDS+=($!)
kubectl -n "${KUBERAY_NAMESPACE}" port-forward svc/kuberay-grafana 13000:80 >/tmp/pf-grafana.log 2>&1 &
PIDS+=($!)

wait_for_url() {
  local url="$1"
  local attempts=15
  for ((i = 1; i <= attempts; i++)); do
    if curl -fsS "${url}" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  echo "ERROR: Timed out waiting for ${url}" >&2
  return 1
}

echo "Verifying GMP query frontend readiness and PromQL query..."
wait_for_url "http://127.0.0.1:19090/-/ready"
PROM_RESPONSE="$(curl -fsS "http://127.0.0.1:19090/api/v1/query?query=up")"
grep -Eq '"status":[[:space:]]*"success"' <<<"${PROM_RESPONSE}"

echo "Verifying Grafana health and provisioned Ray dashboards..."
wait_for_url "http://127.0.0.1:13000/grafana/api/health"
HEALTH_RESPONSE="$(curl -fsS "http://127.0.0.1:13000/grafana/api/health")"
grep -Eq '"database":[[:space:]]*"ok"' <<<"${HEALTH_RESPONSE}"
for uid in \
  rayDefaultDashboard \
  rayDataDashboard \
  rayDataLlmDashboard \
  rayServeDashboard \
  rayServeDeploymentDashboard \
  rayServeLlmDashboard \
  rayServeLlmSglangDashboard \
  rayTrainDashboard; do
  DASHBOARD_RESPONSE="$(curl -fsS "http://127.0.0.1:13000/grafana/api/dashboards/uid/${uid}")"
  grep -Eq "\"uid\":[[:space:]]*\"${uid}\"" <<<"${DASHBOARD_RESPONSE}"
done

echo "KubeRay GMP Prometheus & Grafana runtime verification passed."
