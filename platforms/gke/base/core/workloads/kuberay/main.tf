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

locals {
  kubeconfig_directory = "${path.module}/../../../kubernetes/kubeconfig"
  kubeconfig_file      = "${local.kubeconfig_directory}/${local.kubeconfig_file_name}"

  install_kuberay_operator    = !var.cluster_addons_ray_operator_enabled
  apply_manifests             = local.install_kuberay_operator || var.kuberay_monitoring_enabled
  manifests_directory         = "${local.namespace_directory}/${local.namespace}"
  namespace                   = var.kuberay_kubernetes_namespace
  namespace_directory         = "${local.manifests_directory_root}/namespace"
  namespace_manifest_file     = "${local.namespace_directory}/namespace-${local.namespace}.yaml"
  version_manifests_directory = "${path.module}/manifests/kuberay-${var.kuberay_version}"
}

data "local_file" "kubeconfig" {
  filename = local.kubeconfig_file
}

resource "terraform_data" "namespace" {
  for_each = toset(local.apply_manifests ? ["enabled"] : [])

  input = {
    manifests_dir = local.namespace_directory
  }

  provisioner "local-exec" {
    command     = <<EOT
mkdir -p "${self.input.manifests_dir}"
EOT
    interpreter = ["bash", "-c"]
    working_dir = path.module
  }

  triggers_replace = {
    manifests_dir = local.namespace_directory
  }
}

resource "local_file" "namespace_manifest" {
  for_each = toset(local.apply_manifests ? ["enabled"] : [])

  depends_on = [
    terraform_data.namespace,
  ]

  filename = local.namespace_manifest_file
  content = templatefile(
    "${path.module}/templates/namespace-kuberay-operator.tftpl.yaml",
    {
      namespace = local.namespace
    }
  )
}

module "kubectl_apply_namespace" {
  for_each = toset(local.apply_manifests ? ["enabled"] : [])

  depends_on = [
    local_file.namespace_manifest,
  ]

  source = "../../../modules/kubectl_apply"

  kubeconfig_file             = data.local_file.kubeconfig.filename
  manifest                    = local_file.namespace_manifest["enabled"].filename
  manifest_includes_namespace = true
}

data "helm_template" "kuberay_operator" {
  for_each = toset(local.install_kuberay_operator ? ["enabled"] : [])

  chart        = "kuberay-operator"
  include_crds = true
  name         = "kuberay-operator"
  namespace    = local.namespace
  repository   = "https://ray-project.github.io/kuberay-helm/"
  version      = var.kuberay_version

  values = [
    templatefile(
      "${path.module}/templates/helm/values.tftpl.yaml",
      {
        image_tag = "v${var.kuberay_version}"
      }
    )
  ]
}

resource "terraform_data" "manifests_dir" {
  for_each = toset(local.apply_manifests ? ["enabled"] : [])

  depends_on = [
    module.kubectl_apply_namespace
  ]

  input = {
    manifests_dir         = local.manifests_directory
    monitoring_enabled    = var.kuberay_monitoring_enabled
    version_manifests_dir = local.version_manifests_directory
    version               = var.kuberay_version
  }

  provisioner "local-exec" {
    command     = <<EOT
mkdir -p "${self.input.version_manifests_dir}" && \
mkdir -p "${self.input.manifests_dir}" && \
cp -r templates/workload/patch "${self.input.version_manifests_dir}/" && \
if [ "${self.input.monitoring_enabled}" = "true" ]; then
  mkdir -p "${self.input.version_manifests_dir}/dashboards" && \
  cp dashboards/*.json "${self.input.version_manifests_dir}/dashboards/"
fi
EOT
    interpreter = ["bash", "-c"]
    working_dir = path.module
  }

  provisioner "local-exec" {
    command     = "rm -rf ${self.input.manifests_dir}"
    interpreter = ["bash", "-c"]
    when        = destroy
    working_dir = path.module
  }

  triggers_replace = {
    dashboards_md5 = join(",", [
      for f in sort(fileset("${path.module}/dashboards", "*.json")) :
      filemd5("${path.module}/dashboards/${f}")
    ])
    manifests_dir         = local.manifests_directory
    monitoring_enabled    = var.kuberay_monitoring_enabled
    version_manifests_dir = local.version_manifests_directory
    version               = var.kuberay_version
  }
}

resource "local_file" "kuberay_operator_manifests" {
  for_each = toset(local.install_kuberay_operator ? ["enabled"] : [])

  depends_on = [
    terraform_data.manifests_dir
  ]

  filename = "${local.version_manifests_directory}/manifests.yaml"
  content  = data.helm_template.kuberay_operator["enabled"].manifest
}

resource "local_file" "kuberay_kustomization" {
  for_each = toset(local.apply_manifests ? ["enabled"] : [])

  depends_on = [
    terraform_data.manifests_dir
  ]

  filename = "${local.version_manifests_directory}/kustomization.yaml"
  content = templatefile(
    "${path.module}/templates/workload/kustomization.tftpl.yaml",
    {
      cluster_autopilot_enabled  = var.cluster_autopilot_enabled
      install_kuberay_operator   = local.install_kuberay_operator
      kuberay_monitoring_enabled = var.kuberay_monitoring_enabled
      namespace                  = local.namespace
    }
  )
}

resource "local_file" "kuberay_cluster_pod_monitoring" {
  for_each = toset(var.kuberay_monitoring_enabled ? ["enabled"] : [])

  depends_on = [
    terraform_data.manifests_dir
  ]

  filename = "${local.version_manifests_directory}/cluster-pod-monitoring.yaml"
  content = templatefile(
    "${path.module}/templates/workload/cluster-pod-monitoring.tftpl.yaml",
    {
      install_kuberay_operator = local.install_kuberay_operator
      namespace                = local.namespace
    }
  )
}

resource "local_file" "kuberay_gmp_frontend" {
  for_each = toset(var.kuberay_monitoring_enabled ? ["enabled"] : [])

  depends_on = [
    terraform_data.manifests_dir
  ]

  filename = "${local.version_manifests_directory}/gmp-frontend.yaml"
  content = templatefile(
    "${path.module}/templates/workload/gmp-frontend.tftpl.yaml",
    {
      cluster_project_id        = local.cluster_project_id
      gcp_service_account_email = local.kuberay_monitoring_service_account_email
      gmp_frontend_version      = var.kuberay_gmp_frontend_version
      ksa_name                  = local.kuberay_gmp_frontend_ksa_name
      namespace                 = local.namespace
    }
  )
}

resource "local_file" "kuberay_grafana" {
  for_each = toset(var.kuberay_monitoring_enabled ? ["enabled"] : [])

  depends_on = [
    terraform_data.manifests_dir
  ]

  filename = "${local.version_manifests_directory}/grafana.yaml"
  content = templatefile(
    "${path.module}/templates/workload/grafana.tftpl.yaml",
    {
      grafana_version = var.kuberay_grafana_version
      namespace       = local.namespace
    }
  )
}

resource "terraform_data" "manifests" {
  for_each = toset(local.apply_manifests ? ["enabled"] : [])

  depends_on = [
    local_file.kuberay_cluster_pod_monitoring,
    local_file.kuberay_gmp_frontend,
    local_file.kuberay_grafana,
    local_file.kuberay_kustomization,
    local_file.kuberay_operator_manifests,
  ]

  input = {
    manifests_dir         = local.manifests_directory
    version_manifests_dir = local.version_manifests_directory
    version               = var.kuberay_version
  }

  provisioner "local-exec" {
    command     = <<EOT
cp -r "${self.input.version_manifests_dir}"/* "${self.input.manifests_dir}/"
EOT
    interpreter = ["bash", "-c"]
    working_dir = path.module
  }

  provisioner "local-exec" {
    command     = "rm -rf ${self.input.version_manifests_dir}"
    interpreter = ["bash", "-c"]
    when        = destroy
    working_dir = path.module
  }

  triggers_replace = {
    cluster_pod_monitoring_md5 = try(local_file.kuberay_cluster_pod_monitoring["enabled"].content_md5, "")
    gmp_frontend_md5           = try(local_file.kuberay_gmp_frontend["enabled"].content_md5, "")
    grafana_md5                = try(local_file.kuberay_grafana["enabled"].content_md5, "")
    kustomization_md5          = local_file.kuberay_kustomization["enabled"].content_md5
    manifests_dir              = local.manifests_directory
    manifests_md5              = try(local_file.kuberay_operator_manifests["enabled"].content_md5, "")
    version_manifests_dir      = local.version_manifests_directory
    version                    = var.kuberay_version
  }
}

module "kubectl_apply_manifests" {
  for_each = toset(local.apply_manifests ? ["enabled"] : [])

  depends_on = [
    google_project_iam_member.kuberay_monitoring_viewer,
    google_service_account_iam_member.kuberay_monitoring_workload_identity,
    module.kubectl_apply_namespace,
    terraform_data.manifests,
  ]

  source = "../../../modules/kubectl_apply"

  apply_server_side           = true
  kubeconfig_file             = data.local_file.kubeconfig.filename
  manifest                    = local.version_manifests_directory
  manifest_includes_namespace = false
  namespace                   = local.namespace
  use_kustomize               = true
}
