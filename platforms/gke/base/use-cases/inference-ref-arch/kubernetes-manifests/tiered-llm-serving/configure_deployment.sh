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

export ira_tiered_kubernetes_namespace_name="${ira_tiered_kubernetes_namespace_name:-llm-inference}"
export ira_tiered_kubernetes_service_account_name="${ira_tiered_kubernetes_service_account_name:-llm-inference-sa}"
export ira_tiered_deepseek_model_id="${ira_tiered_deepseek_model_id:-deepseek-ai/DeepSeek-V4-Pro}"
export ira_tiered_gemma4_model_id="${ira_tiered_gemma4_model_id:-google/gemma-4-31b-it}"
export ira_tiered_inference_gateway_url="${ira_tiered_inference_gateway_url:-http://10.128.0.16}"
export ira_tiered_gemini_decisions_api_url="${ira_tiered_gemini_decisions_api_url:-}"
export ira_tiered_external_gateway_address_name="${ira_tiered_external_gateway_address_name:-${cluster_name}-router-ip}"
export ira_tiered_external_gateway_ssl_cert_name="${ira_tiered_external_gateway_ssl_cert_name:-${cluster_name}-router-cert}"
export ira_tiered_external_gateway_hostname="${ira_tiered_external_gateway_hostname:-llm-router.${cluster_name}.endpoints.${cluster_project_id}.cloud.goog}"

envsubst <"${MY_PATH}/base/templates/deployment.tpl.env" | sponge "${MY_PATH}/base/deployment.env"
