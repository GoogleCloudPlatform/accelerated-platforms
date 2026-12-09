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

resource "terraform_data" "render_antigravity_actor" {
  depends_on = [
    google_compute_address.internal_gateway,
    google_storage_bucket_iam_member.gke_agent_agent_snapshots,
  ]

  triggers_replace = {
    agent_namespace       = var.agent_substrate_namespace
    agent_snaps_bucket    = google_storage_bucket.agent_snapshots.name
    inference_gateway_ip  = local.internal_gateway_ip
    inference_namespace   = var.inference_namespace
    replicas              = var.antigravity_actor_replicas
    worktree_storage_size = var.antigravity_worktree_storage_size
  }

  provisioner "local-exec" {
    command     = <<-EOT
      mkdir -p "${local.agent_manifests_directory}"
      OVERLAY_DIR="$(mktemp -d)"
      trap 'rm -rf "$OVERLAY_DIR"' EXIT
      echo "AGENT_SUBSTRATE_NAMESPACE=${var.agent_substrate_namespace}" > "$OVERLAY_DIR/namespace.env"
      cat > "$OVERLAY_DIR/kustomization.yaml" <<'EOF'
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - AGENT_DIR
configMapGenerator:
  - name: agent-substrate-namespace-config
    behavior: replace
    envs:
      - namespace.env
    options:
      disableNameSuffixHash: true
      annotations:
        config.kubernetes.io/local-config: "true"
replicas:
  - name: antigravity-actor
    count: REPLICAS_COUNT
EOF
      sed -i \
        -e "s|AGENT_DIR|$(realpath "${local.agent_substrate_source_dir}")|g" \
        -e "s|REPLICAS_COUNT|${var.antigravity_actor_replicas}|g" \
        "$OVERLAY_DIR/kustomization.yaml"
      python3 -c '
import subprocess, sys, yaml
raw = (
    subprocess.check_output(
        ["kubectl", "kustomize", "--load-restrictor=LoadRestrictionsNone", sys.argv[1]],
        text=True,
    )
    .replace("PROJECT_ID-agent-substrate-snapshots", "${google_storage_bucket.agent_snapshots.name}")
    .replace("10.128.0.16", "${local.internal_gateway_ip}")
    .replace("llm-inference", "${var.inference_namespace}")
    .replace("storage: 20Gi", "storage: ${var.antigravity_worktree_storage_size}")
)
docs = [d for d in yaml.safe_load_all(raw) if d and d.get("kind") != "CiliumNetworkPolicy"]
with open("${local.agent_manifests_directory}/agent-substrate.yaml", "w") as out:
    yaml.safe_dump_all(docs, out, sort_keys=False)
' "$OVERLAY_DIR"
    EOT
    interpreter = ["bash", "-c"]
  }
}

module "kubectl_apply_antigravity_actor" {
  depends_on = [
    terraform_data.render_antigravity_actor,
    module.kubectl_apply_adaptive_router,
  ]

  source = "../../../../../modules/kubectl_apply"

  kubeconfig_file             = data.local_file.kubeconfig.filename
  manifest                    = local.agent_manifests_directory
  manifest_includes_namespace = true
}
