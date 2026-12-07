#!/usr/bin/env bash

# Copyright 2025 Google LLC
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

source "${MY_PATH}/../../../terraform/_shared_config/scripts/set_environment_variables.sh"

export ACCELERATOR_TYPE="${ACCELERATOR_TYPE:-a100}"
if [[ "${ACCELERATOR_TYPE}" != "a100" ]]; then
  echo "Unsupported ACCELERATOR_TYPE='${ACCELERATOR_TYPE}'. Only 'a100' is supported." >&2
  exit 1
fi

envsubst '${mft_model_evaluation_service_account_name} ${mft_bucket_model_name}' < "${MY_PATH}/templates/deployment-a100.tpl.yaml" | sponge "${MY_PATH}/deployment-a100.yaml"
envsubst '${mft_model_evaluation_image_url} ${mft_data_bucket_name} ${ACCELERATOR_TYPE} ${mft_model_evaluation_service_account_name}' < "${MY_PATH}/templates/job.tpl.yaml" | sponge "${MY_PATH}/job.yaml"

