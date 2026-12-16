# GKE Training reference implementation: model_fine_tuning terraservice

## Prerequisites

- The
  [GKE Training reference implementation](/platforms/gke/base/use-cases/training-ref-arch/terraform/README.md)
  is deployed and configured in your repository.
- When `kuberay_monitoring_enabled` is `true` (the default), this terraservice
  applies Gateway resources for Grafana into the `kuberay_kubernetes_namespace`
  namespace, which the `core/workloads/kuberay` terraservice creates. On an
  existing deployment created before KubeRay monitoring was added, re-run
  `deploy-standard.sh` before you apply this terraservice. For more information,
  see the
  [KubeRay monitoring guide](/docs/platforms/gke/base/core/workloads/kuberay/monitoring.md).

## Apply the terraservice

- Use Terraform to apply the terraservice

  ```shell
  export TF_PLUGIN_CACHE_DIR="${ACP_REPO_DIR}/.terraform.d/plugin-cache"
  cd ${ACP_REPO_DIR}/platforms/gke/base/use-cases/training-ref-arch/terraform/model_fine_tuning && \
  rm -rf .terraform/ terraform.tfstate* && \
  terraform init && \
  terraform plan -input=false -out=tfplan && \
  terraform apply -input=false tfplan && \
  rm tfplan
  ```

## Destroy the terraservice

- Use Terraform to destroy the terraservice

  ```shell
  export TF_PLUGIN_CACHE_DIR="${ACP_REPO_DIR}/.terraform.d/plugin-cache"
  cd ${ACP_REPO_DIR}/platforms/gke/base/use-cases/training-ref-arch/terraform/model_fine_tuning &&
  rm -rf .terraform/ terraform.tfstate* &&
  terraform init &&
  terraform destroy -auto-approve
  ```
