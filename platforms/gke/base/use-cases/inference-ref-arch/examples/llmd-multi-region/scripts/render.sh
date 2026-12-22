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

# Rendering helpers. Source this file after lib.sh.
#
# Templates (*.tpl.yaml) under manifests/ are rendered with envsubst into
# ${MR_WORK_DIR}/rendered/<region_key>/, never into the repository, so that the
# checkout stays clean and every region can be rendered independently.

# Only these variables are substituted. Anything else that looks like a shell
# variable (for example, the Kubernetes $(VAR) syntax) is left untouched.
# shellcheck disable=SC2016
MR_TEMPLATE_VARS='${MR_HPA_RUNNING_METRIC} ${MR_HPA_TARGET_RUNNING} ${MR_POD_SNAPSHOTS_BUCKET} ${MR_POD_SNAPSHOT_MEMORY_LIMIT} ${MR_GPU_MACHINE_TYPE} ${MR_ACCELERATOR_TYPE} ${MR_HPA_MAX_REPLICAS} ${MR_HPA_METRIC} ${MR_HPA_TARGET_AVERAGE} ${MR_GPU_HOLD_IMAGE} ${MR_LLMD_GIT_REF} ${MR_REPLICAS_PER_REGION} ${MR_NAMESPACE} ${MR_COMPUTE_CLASS} ${MR_VLLM_IMAGE} ${MR_GPU_COUNT} ${MR_MODELS_BUCKET} ${MR_MODEL_PATH} ${MR_SERVED_MODEL_NAME} ${MR_TENSOR_PARALLEL_SIZE} ${MR_MAX_MODEL_LEN} ${MR_GPU_MEMORY_UTILIZATION} ${MR_NEG_NAME_BASELINE} ${MR_ROUTER_PRIORITY_CLASS} ${MR_ROUTER_RELEASE} ${MR_ROUTER_PRESTOP_SEC}'
export MR_GATEWAY_NAME="${MR_GATEWAY_NAME:-llm-mr-gateway}"
# Cross-region load balancer backend service timeout (seconds), which bounds a
# whole (streaming) response. The regional llm-d router's Envoy keeps the
# upstream chart's timeouts: a 86400 s route timeout, and a 1000 s ext_proc
# message_timeout that limits each exchange with the endpoint picker, not the
# stream.
export MR_BACKEND_TIMEOUT_SEC="${MR_BACKEND_TIMEOUT_SEC:-3600}"

# mr_render_dir <src_dir> <dst_dir>
# Copies src_dir to dst_dir, rendering *.tpl.yaml files to *.yaml.
mr_render_dir() {
  local src="${1}" dst="${2}"
  rm -rf "${dst}"
  mkdir -p "${dst}"
  (cd "${src}" && find . -type d -exec mkdir -p "${dst}/{}" \;)
  while IFS= read -r -d '' f; do
    local rel="${f#"${src}"/}"
    if [[ "${rel}" == *.tpl.yaml ]]; then
      envsubst "${MR_TEMPLATE_VARS}" <"${f}" >"${dst}/${rel%.tpl.yaml}.yaml"
    else
      cp "${f}" "${dst}/${rel}"
    fi
  done < <(find "${src}" -type f -print0)
}

# mr_render_model_server <region_key>
# Renders the model server manifests for one region and prints the directory.
mr_render_model_server() {
  local key="${1}"
  local dst="${MR_WORK_DIR}/rendered/${key}/model-server"
  (
    MR_MODELS_BUCKET="$(mr_models_bucket "${key}")"
    MR_NEG_NAME_BASELINE="$(mr_neg_name "${key}" "baseline")"
    MR_COMPUTE_CLASS="$(mr_compute_class "${key}")"
    MR_POD_SNAPSHOTS_BUCKET="$(mr_pod_snapshots_bucket "${key}")"
    export MR_MODELS_BUCKET MR_NEG_NAME_BASELINE MR_COMPUTE_CLASS MR_POD_SNAPSHOTS_BUCKET
    mr_render_dir "${MR_EXAMPLE_DIR}/manifests/model-server" "${dst}"
  )
  echo "${dst}"
}

# Short name of a router release, used in NEG and backend names.
mr_router_short_name() {
  case "${1}" in
  precise-prefix-cache-routing) echo "ppcr" ;;
  optimized-baseline) echo "ob" ;;
  flow-control) echo "fc" ;;
  *) echo "${1}" ;;
  esac
}

# Router releases deployed in every region. All select the llm-d arm pods.
# The upstream flow-control release is enabled by default (MR_LLMD_FLOW_CONTROL=true).
if [[ -z "${MR_LLMD_ROUTER_RELEASES:-}" ]]; then
  if [[ "${MR_LLMD_FLOW_CONTROL:-true}" == "true" ]]; then
    export MR_LLMD_ROUTER_RELEASES="precise-prefix-cache-routing optimized-baseline flow-control"
  else
    export MR_LLMD_ROUTER_RELEASES="precise-prefix-cache-routing optimized-baseline"
  fi
fi

# Optional override of the prefix-cache-affinity-filter peakPrefillThroughput
# (tokens/s). Upstream calibrated it for Qwen3-32B on H100 80 GB with TP=2; use
# the llm-d calibration recipe to measure the value for other accelerators.
export MR_LLMD_PEAK_PREFILL_THROUGHPUT="${MR_LLMD_PEAK_PREFILL_THROUGHPUT:-}"

# mr_fetch_llmd_values
# Downloads the router values files at the pinned llm-d commit into a local
# cache and prints the cache directory.
mr_fetch_llmd_values() {
  local cache="${MR_WORK_DIR}/llmd/${MR_LLMD_GIT_REF}"
  local base_url="https://raw.githubusercontent.com/llm-d/llm-d/${MR_LLMD_GIT_REF}/guides"
  mkdir -p "${cache}"
  local f
  for f in \
    recipes/router/base.values.yaml \
    recipes/router/features/monitoring-gke.values.yaml \
    precise-prefix-cache-routing/router/precise-prefix-cache-routing.values.yaml \
    optimized-baseline/router/optimized-baseline.values.yaml \
    flow-control/router/flow-control.values.yaml; do
    if [[ ! -s "${cache}/${f}" ]]; then
      mkdir -p "$(dirname "${cache}/${f}")"
      local tmp
      tmp="$(mktemp "$(dirname "${cache}/${f}")/.fetch.XXXXXX")" || return 1
      if ! curl -fsSL --retry 3 "${base_url}/${f}" -o "${tmp}"; then
        rm -f "${tmp}"
        return 1
      fi
      mv -f "${tmp}" "${cache}/${f}"
    fi
  done
  echo "${cache}"
}

# mr_pull_router_chart
# Pulls the pinned llm-d standalone router chart, verifies its OCI digest, and
# prints the path of the unpacked chart.
mr_pull_router_chart() {
  local chart_ref="${MR_LLMD_ROUTER_STANDALONE_CHART}"
  local digest="${MR_LLMD_ROUTER_STANDALONE_CHART_DIGEST}"
  local chart_name="${chart_ref##*/}"
  local dir="${MR_WORK_DIR}/llmd/chart-${chart_name}-${MR_LLMD_ROUTER_CHART_VERSION}"
  if [[ ! -f "${dir}/${chart_name}/Chart.yaml" ]]; then
    mkdir -p "${MR_WORK_DIR}/llmd"
    local tmp_dir out
    tmp_dir="$(mktemp -d "${MR_WORK_DIR}/llmd/.chart.XXXXXX")" || return 1
    out="$(helm pull "${chart_ref}" --version "${MR_LLMD_ROUTER_CHART_VERSION}" --untar --untardir "${tmp_dir}" 2>&1)" || {
      echo "${out}" >&2
      rm -rf "${tmp_dir}"
      return 1
    }
    if [[ -n "${digest}" ]] && ! grep -q "Digest: ${digest}" <<<"${out}"; then
      echo "router chart digest mismatch: expected ${digest}, got: ${out}" >&2
      rm -rf "${tmp_dir}"
      return 1
    fi
    rm -rf "${dir}"
    mv "${tmp_dir}" "${dir}"
  fi
  echo "${dir}/${chart_name}"
}

# mr_render_router <region_key> <release>
# Renders one llm-d router release (InferencePool + EPP) for a region and
# prints the path of the rendered manifest.
mr_render_router() {
  local key="${1}" release="${2}"
  local cache chart dst guide_values
  cache="$(mr_fetch_llmd_values)" || return 1
  chart="$(mr_pull_router_chart)" || return 1
  dst="${MR_WORK_DIR}/rendered/${key}/router"
  mkdir -p "${dst}"

  local src_values="${cache}/${release}/router/${release}.values.yaml"
  guide_values="${dst}/${release}.guide.values.yaml"
  # The token-producer tokenizer model name must match the served model name.
  sed "s|modelName: Qwen/Qwen3-32B|modelName: ${MR_SERVED_MODEL_NAME}|" \
    "${src_values}" >"${guide_values}"
  if grep -q "modelName:" "${src_values}" && ! grep -Fq "modelName: ${MR_SERVED_MODEL_NAME}" "${guide_values}"; then
    mr_die "failed to substitute modelName in ${src_values} (check MR_LLMD_GIT_REF)"
  fi
  if [[ -n "${MR_LLMD_PEAK_PREFILL_THROUGHPUT}" ]]; then
    if grep -q "peakPrefillThroughput:" "${guide_values}"; then
      sed -i "s|peakPrefillThroughput: [0-9]*|peakPrefillThroughput: ${MR_LLMD_PEAK_PREFILL_THROUGHPUT}|" "${guide_values}"
    else
      sed -i "s|- type: prefix-cache-affinity-filter$|- type: prefix-cache-affinity-filter\n          parameters:\n            peakPrefillThroughput: ${MR_LLMD_PEAK_PREFILL_THROUGHPUT}|" "${guide_values}"
    fi
    if ! grep -Fq "peakPrefillThroughput: ${MR_LLMD_PEAK_PREFILL_THROUGHPUT}" "${guide_values}"; then
      mr_die "failed to configure peakPrefillThroughput in ${src_values} (check MR_LLMD_GIT_REF)"
    fi
  fi

  if [[ "${release}" == "flow-control" && -n "${MR_LLMD_FC_MAX_CONCURRENCY}" ]]; then
    sed -i "s|maxConcurrency: [0-9]*|maxConcurrency: ${MR_LLMD_FC_MAX_CONCURRENCY}|" "${guide_values}"
    if ! grep -Fq "maxConcurrency: ${MR_LLMD_FC_MAX_CONCURRENCY}" "${guide_values}"; then
      mr_die "failed to configure maxConcurrency in ${src_values} (check MR_LLMD_GIT_REF)"
    fi
  fi

  local overlay_dir="${dst}/${release}.ha"
  (
    MR_ROUTER_RELEASE="${release}"
    export MR_ROUTER_RELEASE
    mr_render_dir "${MR_EXAMPLE_DIR}/manifests/router/ha" "${overlay_dir}"
  ) || return 1

  helm template "${release}" "${chart}" \
    --namespace "${MR_NAMESPACE}" \
    -f "${cache}/recipes/router/base.values.yaml" \
    -f "${cache}/recipes/router/features/monitoring-gke.values.yaml" \
    -f "${guide_values}" \
    -f "${MR_EXAMPLE_DIR}/manifests/router/values-multi-region.yaml" \
    --set-string "router.epp.image.tag=${MR_LLMD_EPP_IMAGE_TAG}" \
    --set-string "router.epp.image.pullPolicy=IfNotPresent" \
    --set-string "router.proxy.replicas=${MR_ROUTER_PROXY_REPLICAS}" \
    --set-string "router.proxy.presets.envoy.image=${MR_LLMD_ENVOY_IMAGE}" \
    --set-string "router.proxy.presets.envoy.configMap.name=${release}-envoy" \
    >"${overlay_dir}/router-base.yaml" || return 1
  # The chart names the Envoy ConfigMap "envoy" by default, so the router
  # releases in one namespace would overwrite each other's Envoy configuration.
  if ! grep -Fq "name: ${release}-envoy" "${overlay_dir}/router-base.yaml" ||
    grep -Eq "^  name: envoy$" "${overlay_dir}/router-base.yaml"; then
    mr_die "failed to give the Envoy ConfigMap of ${release} a per-release name (check the router chart version)"
  fi
  kustomize build "${overlay_dir}" >"${dst}/${release}.yaml" || return 1
  echo "${dst}/${release}.yaml"
}
