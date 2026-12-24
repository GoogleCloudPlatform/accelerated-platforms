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

envsubst <"${MY_PATH}/base/templates/deployment.tpl.env" | sponge "${MY_PATH}/base/deployment.env"
envsubst <"${MY_PATH}/../../examples/llmd-tiered-torchtpu-fallback/templates/runtime.tpl.env" | sponge "${MY_PATH}/../../examples/llmd-tiered-torchtpu-fallback/runtime.env"
envsubst <"${MY_PATH}/../../examples/llmd-tiered-torchtpu-fallback/templates/hf-token-secrets.tpl.yaml" | sponge "${MY_PATH}/../../examples/llmd-tiered-torchtpu-fallback/hf-token-secrets.yaml"
envsubst <"${MY_PATH}/../../../agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation/templates/namespace.tpl.env" | sponge "${MY_PATH}/../../../agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation/namespace.env"
envsubst <"${MY_PATH}/../../../agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation/templates/mcp-config.tpl.json" | sponge "${MY_PATH}/../../../agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation/mcp-config.json"
