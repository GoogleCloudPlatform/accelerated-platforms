#!/usr/bin/env bash
#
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

# Deploys one experiment arm in every region, waits until it serves through
# the load balancer, and records the spin-up timeline.
#
# Usage: deploy-arm.sh <baseline|llmd> [--backend <ppcr|ob>] [--lb-mode <mode>] [--no-route]
#
#   baseline  plain vLLM Deployment + ServiceExport per region (arm A)
#   llmd      llm-d model servers + router InferencePools (precise prefix cache
#             routing and optimized baseline) per region (arm B)
#
# Unless --no-route is set, the cross-region load balancer is then pointed at
# the arm (set-route.sh) and the time to the first successful completion
# through each region's VIP is recorded.

set -o errexit
set -o nounset
set -o pipefail

MY_PATH="$(
  cd "$(dirname "$0")" >/dev/null 2>&1
  pwd -P
)"
# shellcheck source=/dev/null
source "${MY_PATH}/lib.sh"
# shellcheck source=/dev/null
source "${MY_PATH}/render.sh"

arm="${1:?usage: deploy-arm.sh <baseline|llmd> [--backend <ppcr|ob>] [--lb-mode <mode>] [--no-route]}"
shift
backend=""
backend_explicit="false"
lb_mode="locality"
route="true"
while [[ $# -gt 0 ]]; do
  case "${1}" in
  --backend)
    backend="${2}"
    backend_explicit="true"
    shift 2
    ;;
  --lb-mode) lb_mode="${2}" && shift 2 ;;
  --no-route) route="false" && shift ;;
  *) mr_die "unknown argument: ${1}" ;;
  esac
done
case "${arm}" in
baseline)
  if [[ "${backend_explicit}" == "true" && "${backend}" != "baseline" ]]; then
    mr_die "--backend '${backend}' is not valid for arm 'baseline'"
  fi
  backend="baseline"
  ;;
llmd)
  if [[ "${MR_POD_SNAPSHOTS_ENABLED}" == "true" ]]; then
    if [[ "${backend_explicit}" == "true" && "${backend}" == "ppcr" ]]; then
      mr_die "MR_POD_SNAPSHOTS_ENABLED=true is incompatible with --backend ppcr (restored pods inherit the checkpointed pod's KV-events identity); omit --backend or pass --backend ob"
    fi
    backend="${backend:-ob}"
  else
    backend="${backend:-ppcr}"
  fi
  [[ "${backend}" =~ ^(ppcr|ob)$ ]] || mr_die "--backend for arm 'llmd' must be ppcr or ob"
  ;;
*) mr_die "arm must be one of: baseline, llmd" ;;
esac

mr_require_example_tools
startup_root="${MR_RESULTS_DIR}/startup/${MR_RUN_ID}/${arm}"
mkdir -p "${startup_root}"

apply_common() {
  local key="${1}" dst="${MR_WORK_DIR}/rendered/${1}/common"
  mr_render_dir "${MR_EXAMPLE_DIR}/manifests/common" "${dst}"
  mr_kubectl "${key}" apply -f "${dst}/compute-class-bench.yaml" || return 1
  mr_kubectl "${key}" apply -f "${dst}/compute-class-gpu-obtainable.yaml" || return 1
  mr_kubectl "${key}" apply -f "${dst}/priority-class-router.yaml" || return 1
  # vLLM metrics come from GKE automatic application monitoring. A second
  # PodMonitoring for the same pods would create a duplicate series per pod,
  # which breaks the HPA's per-pod metric.
  mr_kubectl "${key}" delete podmonitoring vllm-model-servers -n "${MR_NAMESPACE}" --ignore-not-found || return 1
  mr_kubectl "${key}" apply -f "${dst}/probe-client.yaml" || return 1
  mr_kubectl "${key}" rollout status deploy/probe-client -n "${MR_NAMESPACE}" --timeout=600s
}

podsnapshots_on() { [[ "${MR_POD_SNAPSHOTS_ENABLED}" == "true" && "${arm}" == "llmd" ]]; }

check_podsnapshot_prereqs() {
  local key="${1}"
  if [[ "${MR_GPU_COUNT}" != "1" || "${MR_TENSOR_PARALLEL_SIZE}" != "1" ]]; then
    mr_die "GKE Pod snapshots require single-GPU pods (MR_GPU_COUNT=1 and MR_TENSOR_PARALLEL_SIZE=1); got MR_GPU_COUNT=${MR_GPU_COUNT}, MR_TENSOR_PARALLEL_SIZE=${MR_TENSOR_PARALLEL_SIZE}"
  fi
  if ! mr_kubectl "${key}" get crd \
    podsnapshots.podsnapshot.gke.io \
    podsnapshotpolicies.podsnapshot.gke.io \
    podsnapshotstorageconfigs.podsnapshot.gke.io >/dev/null 2>&1; then
    mr_die "Pod snapshot CRDs are missing in region '${key}'; run: MR_POD_SNAPSHOTS_ENABLED=true ACP_DEPLOY_CORE_PLATFORM=false scripts/deploy-all.sh --regions-only"
  fi
  if ! gcloud storage buckets describe "gs://$(mr_pod_snapshots_bucket "${key}")" --project "${MR_PROJECT_ID}" >/dev/null 2>&1; then
    mr_die "Pod snapshot bucket gs://$(mr_pod_snapshots_bucket "${key}") is missing in region '${key}'; run: MR_POD_SNAPSHOTS_ENABLED=true ACP_DEPLOY_CORE_PLATFORM=false scripts/deploy-all.sh --regions-only"
  fi
}

# Succeeds when a Pod snapshot of the llm-d model servers is available in the
# region (PodSnapshot Ready condition with reason AllSnapshotsAvailable).
snapshot_available() {
  mr_kubectl "${1}" get podsnapshots -n "${MR_NAMESPACE}" -o json 2>/dev/null |
    jq -e '[.items[]? | select(.spec.policyName == "llmd-model-servers" and any(.status.conditions[]?; .type == "Ready" and .reason == "AllSnapshotsAvailable"))] | length > 0' >/dev/null
}

apply_model_servers() {
  local key="${1}" dir overlay_dir bootstrap="false" replicas_patch="" hpa_owns_replicas="false"
  dir="$(mr_render_model_server "${key}")"
  overlay_dir="${dir}/${arm}"
  if podsnapshots_on; then
    overlay_dir="${dir}/llmd-podsnapshot"
    kustomize build "${overlay_dir}" >"${dir}/${arm}.rendered.yaml" || return 1
    local sha old_sha
    sha="$("${MR_PYTHON}" -c 'import hashlib, json, sys, yaml; t = next(d["spec"]["template"] for d in yaml.safe_load_all(sys.stdin) if d and d.get("kind") == "Deployment"); print(hashlib.sha256(json.dumps(t, sort_keys=True).encode()).hexdigest())' <"${dir}/${arm}.rendered.yaml")" || return 1
    old_sha="$(mr_kubectl "${key}" get podsnapshotpolicy llmd-model-servers -n "${MR_NAMESPACE}" \
      -o jsonpath='{.metadata.annotations.acp-mr/pod-template-sha256}' 2>/dev/null || true)"
    if [[ "${old_sha}" != "${sha}" ]]; then
      # The pod spec changed, or its hash is unknown (first deployment, or the
      # policy was deleted while Pod snapshots were off): existing snapshots
      # may not match it.
      mr_log "Pod template hash in ${key} changed from '${old_sha}'; deleting any existing Pod snapshots"
      mr_kubectl "${key}" delete podsnapshots --all -n "${MR_NAMESPACE}" --wait=true || return 1
    fi
    mr_kubectl "${key}" apply -f "${dir}/llmd-podsnapshot/storage-config.yaml" -f "${dir}/llmd-podsnapshot/policy.yaml" || return 1
    mr_kubectl "${key}" annotate podsnapshotpolicy llmd-model-servers -n "${MR_NAMESPACE}" --overwrite \
      "acp-mr/pod-template-sha256=${sha}" || return 1
    if ! snapshot_available "${key}"; then
      # Zero-downtime bootstrap: create a dedicated 1-replica snapshot-source
      # Deployment with an identical container spec (for PodSnapshot hash
      # matching) but acp-mr/arm=llmd-snapshot-source so the EPP never routes
      # live traffic to it and any existing serving Deployment stays up.
      bootstrap="true"
      touch "${dir}/podsnapshot.bootstrap"
      "${MR_PYTHON}" -c 'import sys, yaml
with open(sys.argv[1], encoding="utf-8") as f:
    docs = [d for d in yaml.safe_load_all(f) if d and d.get("kind") == "Deployment" and d["metadata"]["name"] == sys.argv[2]]
assert len(docs) == 1, "expected one model server Deployment"
src = docs[0]
src["metadata"]["name"] = sys.argv[2] + "-snap-src"
src["spec"]["replicas"] = 1
src["spec"]["selector"]["matchLabels"]["acp-mr/arm"] = "llmd-snapshot-source"
src["spec"]["template"]["metadata"]["labels"]["acp-mr/arm"] = "llmd-snapshot-source"
yaml.safe_dump(src, sys.stdout, sort_keys=False)' "${dir}/${arm}.rendered.yaml" "$(model_server_deployment)" >"${dir}/snapshot-source.yaml" || return 1
      mr_kubectl "${key}" delete deployment gpu-hold -n "${MR_NAMESPACE}" --ignore-not-found --wait=true || return 1
      mr_kubectl "${key}" apply -f "${dir}/snapshot-source.yaml" || return 1
      return 0
    fi
  elif [[ "${arm}" == "llmd" ]] && mr_kubectl "${key}" get crd podsnapshotpolicies.podsnapshot.gke.io >/dev/null 2>&1; then
    mr_kubectl "${key}" delete podsnapshotpolicy llmd-model-servers -n "${MR_NAMESPACE}" --ignore-not-found || return 1
  fi
  if [[ "${MR_HPA_ENABLED}" == "true" ]]; then
    # shellcheck disable=SC2016
    MR_HPA_DEPLOYMENT="$(model_server_deployment)" MR_HPA_ARM="${arm}" \
      envsubst '${MR_HPA_DEPLOYMENT} ${MR_HPA_ARM}' <"${dir}/hpa.yaml" >"${dir}/${arm}.hpa.yaml"
    # When the Deployment already exists, leave its replica count to the HPA:
    # re-applying spec.replicas would scale a scaled-out arm back down.
    if [[ "${bootstrap}" != "true" ]] && mr_kubectl "${key}" get deployment "$(model_server_deployment)" -n "${MR_NAMESPACE}" >/dev/null 2>&1; then
      replicas_patch='[{"op": "remove", "path": "/spec/replicas"}]'
      hpa_owns_replicas="true"
    fi
  else
    # Ensure no pre-existing HPA overrides fixed-replica deployments.
    mr_kubectl "${key}" delete hpa -l "acp-mr/arm=${arm}" -n "${MR_NAMESPACE}" --ignore-not-found || return 1
  fi
  if [[ -n "${replicas_patch}" ]]; then
    printf '%s\n' "${replicas_patch}" >"${overlay_dir}/patch-replicas.json"
    (cd "${overlay_dir}" && kustomize edit add patch --path patch-replicas.json --kind Deployment) || return 1
  fi
  kustomize build "${overlay_dir}" >"${dir}/${arm}.rendered.yaml" || return 1
  # Release the GPU nodes held by delete-arm.sh --hold-gpus (if any) right
  # before the model servers are created, so that they land on those nodes.
  mr_kubectl "${key}" delete deployment gpu-hold -n "${MR_NAMESPACE}" --ignore-not-found --wait=true || return 1
  if [[ "${hpa_owns_replicas}" == "true" ]]; then
    # Client-side apply deletes fields that are in the last-applied
    # configuration but not in the new one, so dropping spec.replicas from the
    # manifest alone would reset an HPA-scaled Deployment to 1 replica. Strip
    # only spec.replicas from the existing last-applied configuration so that
    # overlay transitions (e.g. startupProbe.httpGet -> startupProbe.exec for
    # Pod snapshots) still delete removed fields cleanly.
    local last_applied
    last_applied="$(mr_kubectl "${key}" get deployment "$(model_server_deployment)" -n "${MR_NAMESPACE}" \
      -o jsonpath='{.metadata.annotations.kubectl\.kubernetes\.io/last-applied-configuration}' 2>/dev/null || true)"
    if [[ -n "${last_applied}" ]]; then
      "${MR_PYTHON}" -c 'import json, sys
doc = json.loads(sys.stdin.read())
doc.get("spec", {}).pop("replicas", None)
json.dump(doc, sys.stdout)' <<<"${last_applied}" >"${dir}/${arm}.deployment.yaml" || return 1
      mr_kubectl "${key}" apply set-last-applied --create-annotation=true -f "${dir}/${arm}.deployment.yaml" || return 1
    fi
  fi
  mr_kubectl "${key}" apply -f "${dir}/${arm}.rendered.yaml" || return 1
  if [[ "${MR_HPA_ENABLED}" == "true" && "${bootstrap}" != "true" ]]; then
    mr_kubectl "${key}" apply -f "${dir}/${arm}.hpa.yaml" || return 1
  fi
  if [[ "${arm}" == "baseline" ]]; then
    expose_service_neg "${key}" "${MR_NAMESPACE}" "vllm-baseline" "8000" "baseline" >/dev/null || return 1
  fi
}

# After a Pod snapshot bootstrap: wait for AllSnapshotsAvailable (fail fast on
# timeout rather than silently falling back to cold starts), delete the
# designated snapshot-source Deployment to free its GPU, and roll out the
# serving Deployment (restoring from the snapshot) + HPA.
finish_snapshot_bootstrap() {
  local key="${1}" dir="${MR_WORK_DIR}/rendered/${1}/model-server"
  local src_dep
  src_dep="$(model_server_deployment)-snap-src"
  if ! mr_stage "pod_snapshot_available/${arm}" "region/${key}" \
    mr_wait_for "${MR_POD_SNAPSHOT_TIMEOUT_S}" 20 "Pod snapshot in ${key}" snapshot_available "${key}"; then
    mr_kubectl "${key}" delete deployment "${src_dep}" -n "${MR_NAMESPACE}" --ignore-not-found || true
    mr_log "ERROR: no Pod snapshot became available in ${key} within ${MR_POD_SNAPSHOT_TIMEOUT_S}s"
    return 1
  fi
  mr_kubectl "${key}" delete deployment "${src_dep}" -n "${MR_NAMESPACE}" --ignore-not-found --wait=true || return 1
  rm -f "${dir}/podsnapshot.bootstrap"
  apply_model_servers "${key}" || return 1
  mr_stage "arm_pods_restored/${arm}" "region/${key}" wait_ready "${key}"
}

apply_routers() {
  local key="${1}" release file
  for release in ${MR_LLMD_ROUTER_RELEASES}; do
    file="$(mr_render_router "${key}" "${release}")" || return 1
    # Remove any legacy sidecar-mode EPP Deployment before applying the HA
    # StatefulSet (<release>-epp) + Envoy proxy Deployment (<release>-proxy).
    mr_kubectl "${key}" delete deploy "${release}-epp" -n "${MR_NAMESPACE}" --ignore-not-found || return 1
    mr_kubectl "${key}" apply --server-side --force-conflicts -f "${file}" || return 1
  done
  for release in ${MR_LLMD_ROUTER_RELEASES}; do
    mr_kubectl "${key}" rollout status "statefulset/${release}-epp" -n "${MR_NAMESPACE}" --timeout=900s || return 1
    mr_kubectl "${key}" rollout status "deploy/${release}-proxy" -n "${MR_NAMESPACE}" --timeout=900s || return 1
    # If upgrading from legacy sidecar mode, remove any stale ServiceNetworkEndpointGroup
    # still labelled for <release>-epp before exposing <release>-proxy under the same NEG name.
    local neg_name neg_svc
    neg_name="$(mr_neg_name "${key}" "$(mr_router_short_name "${release}")")"
    neg_svc="$(mr_kubectl "${key}" get svcneg "${neg_name}" -n "${MR_NAMESPACE}" \
      -o jsonpath='{.metadata.labels.networking\.gke\.io/service-name}' 2>/dev/null || true)"
    if [[ "${neg_svc}" == "${release}-epp" ]]; then
      mr_kubectl "${key}" delete svcneg "${neg_name}" -n "${MR_NAMESPACE}" --ignore-not-found --wait=true --timeout=120s || return 1
    fi
    # HA Standalone Mode: expose the Envoy proxy Service (<release>-proxy:80)
    # as GKE standalone zonal NEGs via terraform/multi-region/helpers.sh.
    expose_service_neg "${key}" "${MR_NAMESPACE}" "${release}-proxy" "80" "$(mr_router_short_name "${release}")" >/dev/null || return 1
  done
}

model_server_deployment() {
  echo "precise-prefix-cache-routing-gpu-vllm-decode-${arm}"
}

wait_ready() {
  local key="${1}" target
  target="$(model_server_deployment)"
  if [[ -f "${MR_WORK_DIR}/rendered/${key}/model-server/podsnapshot.bootstrap" ]]; then
    target="${target}-snap-src"
  fi
  mr_kubectl "${key}" rollout status "deploy/${target}" -n "${MR_NAMESPACE}" --timeout=3600s
}

collect_startup() {
  local key="${1}" dir="${startup_root}/${1}"
  mkdir -p "${dir}/logs"
  mr_kubectl "${key}" get pods -n "${MR_NAMESPACE}" -l "acp-mr/arm=${arm}" -o json >"${dir}/pods.json"
  mr_kubectl "${key}" get nodes -o json >"${dir}/nodes.json"
  mr_kubectl "${key}" get events -n "${MR_NAMESPACE}" -o json >"${dir}/events.json"
  local pod
  for pod in $(jq -r '.items[].metadata.name' "${dir}/pods.json"); do
    mr_kubectl "${key}" logs --timestamps -n "${MR_NAMESPACE}" "${pod}" -c modelserver >"${dir}/logs/${pod}.log" 2>&1 || true
  done
}

declare -A apply_epoch ready_epoch
for key in ${MR_REGION_KEYS}; do
  mr_validate_region_key "${key}"
  if podsnapshots_on; then
    check_podsnapshot_prereqs "${key}"
  fi
done
for key in ${MR_REGION_KEYS}; do
  mr_stage "arm_apply_common/${arm}" "region/${key}" apply_common "${key}"
done

for key in ${MR_REGION_KEYS}; do
  apply_epoch[${key}]="$(date +%s.%N)"
  mr_stage "arm_apply_model_servers/${arm}" "region/${key}" apply_model_servers "${key}"
  if [[ "${arm}" == "llmd" ]]; then
    mr_stage "arm_apply_routers/${arm}" "region/${key}" apply_routers "${key}"
  fi
done

# Wait for every region in parallel.
pids=()
for key in ${MR_REGION_KEYS}; do
  (mr_stage "arm_pods_ready/${arm}" "region/${key}" wait_ready "${key}") &
  pids+=($!)
done
ready_failed="false"
for pid in "${pids[@]}"; do wait "${pid}" || ready_failed="true"; done
[[ "${ready_failed}" == "false" ]] ||
  mr_die "One or more regions failed waiting for ${arm} model server pods to become ready (see the errors above)"
if podsnapshots_on; then
  pids=()
  for key in ${MR_REGION_KEYS}; do
    if [[ -f "${MR_WORK_DIR}/rendered/${key}/model-server/podsnapshot.bootstrap" ]]; then
      finish_snapshot_bootstrap "${key}" &
      pids+=($!)
    fi
  done
  failed="false"
  for pid in "${pids[@]}"; do wait "${pid}" || failed="true"; done
  [[ "${failed}" == "false" ]] ||
    mr_die "Restoring the llm-d model servers after the Pod snapshot bootstrap failed (see the errors above); fix the cause and re-run scripts/deploy-arm.sh llmd"
fi
for key in ${MR_REGION_KEYS}; do
  ready_epoch[${key}]="$(date +%s.%N)"
  mr_stage "arm_collect_startup/${arm}" "region/${key}" collect_startup "${key}"
done

if [[ "${route}" == "true" ]]; then
  "${MY_PATH}/set-route.sh" --backend "${backend}" --lb-mode "${lb_mode}"
fi

for key in ${MR_REGION_KEYS}; do
  first_ok="null"
  if [[ "${route}" == "true" ]]; then
    first_ok="$(jq -r --arg k "${key}" '.vips[$k].first_ok_epoch_s' "${MR_RESULTS_DIR}/gateway/active.json")"
  fi
  jq -n \
    --arg arm "${arm}" --arg backend "${backend}" --arg region "$(mr_region "${key}")" \
    --argjson apply "${apply_epoch[${key}]}" --argjson ready "${ready_epoch[${key}]}" \
    --argjson first_ok "${first_ok}" \
    '{arm: $arm, backend: $backend, region: $region, apply_epoch_s: $apply, all_pods_ready_observed_epoch_s: $ready, first_ok_via_gateway_epoch_s: $first_ok}' \
    >"${startup_root}/${key}/markers.json"
done

mr_log "Arm ${arm} deployed. Startup artifacts: ${startup_root}"
