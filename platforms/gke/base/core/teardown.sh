#!/usr/bin/env bash
#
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
set -o pipefail

MY_PATH="$(
  cd "$(dirname "$0")" >/dev/null 2>&1
  pwd -P
)"

# Set repository values
ACP_REPO_DIR="$(realpath ${MY_PATH}/../../../../)"
ACP_PLATFORM_BASE_DIR="${ACP_REPO_DIR}/platforms/gke/base"
ACP_PLATFORM_CORE_DIR="${ACP_PLATFORM_BASE_DIR}/core"

# Enable Terraform plugin caching and specifies location of the plugin cache directory
export TF_PLUGIN_CACHE_DIR="${ACP_REPO_DIR}/.terraform.d/plugin-cache"

# shellcheck disable=SC1091
source "${ACP_PLATFORM_CORE_DIR}/functions.sh"

declare -a terraservices
if [[ -v CORE_TERRASERVICES_DESTROY ]] && [[ -n "${CORE_TERRASERVICES_DESTROY:-""}" ]]; then
  ParseSpaceSeparatedBashArray "${CORE_TERRASERVICES_DESTROY}" "terraservices"
else
  echo "CORE_TERRASERVICES_DESTROY was not set, exiting..."
  exit 1
fi
echo "Core platform Terraservices to destroy: ${terraservices[*]}"

if [[ " ${terraservices[*]} " =~ [[:space:]]workloads/agent_substrate[[:space:]] ]]; then
  export TF_VAR_cluster_enable_k8s_beta_apis="${TF_VAR_cluster_enable_k8s_beta_apis:-[\"certificates.k8s.io/v1beta1/clustertrustbundles\",\"certificates.k8s.io/v1beta1/podcertificaterequests\"]}"
fi

# When destroying the initialize service, this script resets the files in the
# checkout that are shared by every platform deployed from it: generated
# *.auto.tfvars, kubeconfig files, and manifests. Set
# ACP_TEARDOWN_RESET_CHECKOUT to "false" to keep them, for example when other
# platforms (such as other regions) that were deployed from the same checkout
# are still running. The generated backend.tf files are removed in both cases,
# because they point to the state bucket that this script destroys.
ACP_TEARDOWN_RESET_CHECKOUT="${ACP_TEARDOWN_RESET_CHECKOUT:-"true"}"
if [[ "${ACP_TEARDOWN_RESET_CHECKOUT}" != "true" ]] && [[ "${ACP_TEARDOWN_RESET_CHECKOUT}" != "false" ]]; then
  echo "ACP_TEARDOWN_RESET_CHECKOUT must be set to 'true' or 'false', got: '${ACP_TEARDOWN_RESET_CHECKOUT}'. Exiting..."
  exit 1
fi

# shellcheck disable=SC1091
source "${ACP_PLATFORM_BASE_DIR}/_shared_config/scripts/set_environment_variables.sh"

# shellcheck disable=SC2154 # Variable is defined as a terraform output and sourced in other scripts
cd "${ACP_PLATFORM_CORE_DIR}/initialize" &&
  echo "Current directory: $(pwd)" &&
  sed -i "s/^\([[:blank:]]*bucket[[:blank:]]*=\).*$/\1 \"${terraform_bucket_name}\"/" "${ACP_PLATFORM_CORE_DIR}/initialize/backend.tf.bucket" &&
  cp backend.tf.bucket backend.tf &&
  rm -rf .terraform/ &&
  terraform init &&
  terraform plan -input=false -out=tfplan &&
  terraform apply -input=false tfplan || exit 1
rm tfplan

for terraservice in "${terraservices[@]}"; do
  if [[ "${terraservice}" != "initialize" ]]; then
    cd "${ACP_PLATFORM_CORE_DIR}/${terraservice}" &&
      echo "Current directory: $(pwd)" &&
      rm -rf .terraform/ &&
      terraform init &&
      terraform destroy -auto-approve || exit 1
    rm -rf .terraform/ manifests/
  # Destroy the backend only if we're destroying the initialize service,
  # otherwise we wouldn't be able to support a tiered core platform provisioning
  # and teardown
  else
    cd "${ACP_PLATFORM_CORE_DIR}/${terraservice}" &&
      echo "Current directory: $(pwd)" &&
      rm -rf backend.tf &&
      terraform init -force-copy -lock=false -migrate-state || exit 1

    if [[ "${ACP_TEARDOWN_RESET_CHECKOUT}" == "false" ]]; then
      # Stop managing the generated shared *.auto.tfvars files, so that
      # destroying the initialize service doesn't delete them.
      while read -r resource_address; do
        if [[ "${resource_address}" == local_file.shared_config_* ]]; then
          terraform state rm -lock=false "${resource_address}" || exit 1
        fi
      done < <(terraform state list)
    fi

    # Quote the globbing expression because we don't want to expand it with the
    # shell
    gcloud storage rm -r "gs://${terraform_bucket_name}/*" &&
      terraform destroy -auto-approve || exit 1

    rm -rf \
      "${ACP_PLATFORM_BASE_DIR}/_shared_config/.terraform/" \
      "${ACP_PLATFORM_BASE_DIR}/_shared_config"/terraform.tfstate* \
      "${ACP_PLATFORM_CORE_DIR}/initialize/.terraform/" \
      "${ACP_PLATFORM_CORE_DIR}/initialize"/terraform.tfstate*

    if [[ "${ACP_TEARDOWN_RESET_CHECKOUT}" == "true" ]]; then
      rm -rf \
        "${ACP_PLATFORM_BASE_DIR}/kubernetes/kubeconfig" \
        "${ACP_PLATFORM_BASE_DIR}/kubernetes/manifests"

      git restore \
        "${ACP_PLATFORM_BASE_DIR}/_shared_config"/*.auto.tfvars \
        "${ACP_PLATFORM_BASE_DIR}/kubernetes/kubeconfig/.gitkeep" \
        "${ACP_PLATFORM_BASE_DIR}/kubernetes/manifests/.gitkeep" \
        "${ACP_PLATFORM_CORE_DIR}/initialize/backend.tf.bucket"
    else
      echo "ACP_TEARDOWN_RESET_CHECKOUT is 'false', keeping the shared configuration, kubeconfig, and manifests files."
    fi
  fi
done
