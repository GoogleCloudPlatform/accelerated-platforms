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

"""Unit tests for the tiered TorchTPU v6e LLM serving and Agent Substrate stacks."""

import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

import yaml

REPO_ROOT = Path(__file__).resolve().parents[8]
SERVING_DIR = (
    REPO_ROOT / "platforms/gke/base/use-cases/inference-ref-arch/examples/"
    "llmd-tiered-torchtpu-fallback"
)
AGENTIC_DIR = (
    REPO_ROOT / "platforms/gke/base/use-cases/agentic-ref-arch/kubernetes-manifests/"
    "agent-substrate-isolation"
)
CCC_FILES = [
    REPO_ROOT / "platforms/gke/base/core/custom_compute_class/templates/manifests/"
    "tpu/v6e/custom-compute-tpu-v6e-2x4-strict.yaml",
    REPO_ROOT / "platforms/gke/base/core/custom_compute_class/templates/manifests/"
    "tpu/v6e/custom-compute-tpu-v6e-2x2-strict.yaml",
    REPO_ROOT / "platforms/gke/base/core/custom_compute_class/templates/manifests/"
    "gpu/h100-80gb/custom-compute-gpu-h100-80gb-high-x8-strict.yaml",
    REPO_ROOT / "platforms/gke/base/core/custom_compute_class/templates/manifests/"
    "gpu/l4-24gb/custom-compute-gpu-l4-24gb-x4-strict.yaml",
]

SECRET_PATTERN = re.compile(r"hf_[A-Za-z0-9]{10,}|AIza[0-9A-Za-z-_]{20,}")
MODEL_TOKENS = ("deepseek", "gemma", "llama", "qwen")


def _load_yaml_docs(paths: list[Path]) -> list[dict]:
    docs: list[dict] = []
    for path in paths:
        for doc in yaml.safe_load_all(path.read_text(encoding="utf-8")):
            if doc:
                docs.append(doc)
    return docs


def _kustomize_render(path: Path) -> list[dict]:
    rendered = subprocess.check_output(
        ["kubectl", "kustomize", str(path)],
        text=True,
    )
    return [doc for doc in yaml.safe_load_all(rendered) if doc]


class TestTieredLlmServingManifests(unittest.TestCase):
    """Validates YAML hygiene, ComputeClasses, workloads, routing, and isolation."""

    def test_yaml_hygiene_headers_and_no_hardcoded_secrets(self) -> None:
        yaml_files = (
            list(SERVING_DIR.rglob("*.yaml"))
            + list(AGENTIC_DIR.rglob("*.yaml"))
            + CCC_FILES
        )
        self.assertGreaterEqual(len(yaml_files), 24)
        for yaml_file in yaml_files:
            content = yaml_file.read_text(encoding="utf-8")
            self.assertIn(
                "Licensed under the Apache License, Version 2.0",
                content,
                f"Missing Apache 2.0 header in {yaml_file}",
            )
            self.assertTrue(
                content.endswith("\n"),
                f"Missing trailing newline in {yaml_file}",
            )
            self.assertIsNone(
                SECRET_PATTERN.search(content),
                f"Potential hardcoded secret detected in {yaml_file}",
            )
            # Ensure every YAML file parses cleanly.
            docs = list(yaml.safe_load_all(content))
            self.assertTrue(
                any(docs),
                f"Empty YAML file: {yaml_file}",
            )

    def test_core_compute_classes_model_agnostic_and_strict(self) -> None:
        ccc_names = set()
        for ccc_file in CCC_FILES:
            doc = yaml.safe_load(ccc_file.read_text(encoding="utf-8"))
            self.assertEqual(doc["apiVersion"], "cloud.google.com/v1")
            self.assertEqual(doc["kind"], "ComputeClass")
            name = doc["metadata"]["name"]
            ccc_names.add(name)
            for token in MODEL_TOKENS:
                self.assertNotIn(
                    token,
                    name.lower(),
                    f"ComputeClass name must be model-agnostic: {name}",
                )
            spec = doc["spec"]
            self.assertTrue(
                spec.get("nodePoolAutoCreation", {}).get("enabled"),
                f"nodePoolAutoCreation.enabled must be true for {name}",
            )
            self.assertEqual(
                spec.get("whenUnsatisfiable"),
                "DoNotScaleUp",
                f"whenUnsatisfiable must be DoNotScaleUp for {name}",
            )
            self.assertGreaterEqual(len(spec.get("priorities", [])), 2)
        self.assertEqual(
            ccc_names,
            {
                "tpu-v6e-2x4-strict",
                "tpu-v6e-2x2-strict",
                "gpu-h100-80gb-high-x8-strict",
                "gpu-l4-24gb-x4-strict",
            },
        )

    def test_serving_workloads_ports_probes_and_routing_integrity(self) -> None:
        manifest_files = [
            p
            for p in (SERVING_DIR / "manifests").rglob("*.yaml")
            if p.name != "kustomization.yaml"
        ]
        docs = _load_yaml_docs(manifest_files)
        ccc_names = {
            yaml.safe_load(f.read_text(encoding="utf-8"))["metadata"]["name"]
            for f in CCC_FILES
        }

        serving_labels: list[tuple[str, dict]] = []
        epp_services: dict[str, set[int]] = {}
        inference_pools: dict[str, dict] = {}
        http_routes: list[dict] = []

        for doc in docs:
            kind = doc["kind"]
            name = doc["metadata"]["name"]
            if kind == "Service":
                epp_services[name] = {p["port"] for p in doc["spec"].get("ports", [])}
            elif kind == "InferencePool":
                inference_pools[name] = doc["spec"]
                self.assertIn(8000, [p["number"] for p in doc["spec"]["targetPorts"]])
            elif kind == "HTTPRoute":
                http_routes.append(doc)
            elif kind in ("LeaderWorkerSet", "Deployment") and "epp" not in name:
                if kind == "LeaderWorkerSet":
                    lwt = doc["spec"]["leaderWorkerTemplate"]
                    tmpl = lwt.get("leaderTemplate") or lwt["workerTemplate"]
                else:
                    tmpl = doc["spec"]["template"]

                labels = tmpl["metadata"]["labels"]
                serving_labels.append((name, labels))
                cc = (
                    tmpl["spec"]
                    .get("nodeSelector", {})
                    .get("cloud.google.com/compute-class")
                )
                self.assertIn(
                    cc,
                    ccc_names,
                    f"Workload {name} references unknown ComputeClass {cc}",
                )

                container = tmpl["spec"]["containers"][0]
                ports = {p["containerPort"] for p in container.get("ports", [])}
                self.assertIn(8000, ports)
                for probe in ("startupProbe", "readinessProbe", "livenessProbe"):
                    http_get = container.get(probe, {}).get("httpGet", {})
                    self.assertEqual(http_get.get("path"), "/health")
                    self.assertEqual(http_get.get("port"), 8000)

                # Verify Secret Manager CSI usage (no hardcoded HF token).
                volumes = {v["name"]: v for v in tmpl["spec"].get("volumes", [])}
                self.assertIn("hf-token-csi", volumes)
                self.assertEqual(
                    volumes["hf-token-csi"]["csi"]["volumeAttributes"][
                        "secretProviderClass"
                    ],
                    "hf-token-spc",
                )

        self.assertEqual(
            set(inference_pools.keys()),
            {
                "reasoning-tpu-pool",
                "reasoning-gpu-pool",
                "fast-tpu-pool",
                "fast-gpu-pool",
            },
        )
        for pool_name, spec in inference_pools.items():
            match_labels = spec["selector"]["matchLabels"]
            matched = [
                workload_name
                for workload_name, workload_labels in serving_labels
                if all(workload_labels.get(k) == v for k, v in match_labels.items())
            ]
            self.assertTrue(
                matched,
                f"InferencePool {pool_name} selector matched 0 workloads",
            )
            target_ports = [p["number"] for p in spec["targetPorts"]]
            self.assertIn(8000, target_ports)
            epp_ref = spec["endpointPickerRef"]
            self.assertIn(epp_ref["name"], epp_services)
            self.assertIn(epp_ref["port"]["number"], epp_services[epp_ref["name"]])

        self.assertEqual(len(http_routes), 2)
        for route in http_routes:
            for rule in route["spec"]["rules"]:
                for ref in rule["backendRefs"]:
                    if ref["kind"] == "InferencePool":
                        self.assertIn(ref["name"], inference_pools)

    def test_cilium_network_policy_denies_metadata_and_apiserver(self) -> None:
        cnp_path = AGENTIC_DIR / "cilium-networkpolicy.yaml"
        doc = yaml.safe_load(cnp_path.read_text(encoding="utf-8"))
        self.assertEqual(doc["apiVersion"], "cilium.io/v2")
        self.assertEqual(doc["kind"], "CiliumNetworkPolicy")
        spec = doc["spec"]

        denied_cidrs = [
            cidr
            for rule in spec.get("egressDeny", [])
            for cidr in rule.get("toCIDR", [])
        ]
        denied_entities = [
            entity
            for rule in spec.get("egressDeny", [])
            for entity in rule.get("toEntities", [])
        ]
        self.assertIn("169.254.169.254/32", denied_cidrs)
        self.assertIn("kube-apiserver", denied_entities)

    def test_pod_snapshots_for_vllm_serving_and_agents(self) -> None:
        # 1. Verify vLLM serving PodSnapshotStorageConfig & PodSnapshotPolicy
        vllm_storage = yaml.safe_load(
            (SERVING_DIR / "manifests/podsnapshot/storage-config.yaml").read_text(
                encoding="utf-8"
            )
        )
        vllm_policy = yaml.safe_load(
            (SERVING_DIR / "manifests/podsnapshot/policy.yaml").read_text(
                encoding="utf-8"
            )
        )
        self.assertEqual(vllm_storage["apiVersion"], "podsnapshot.gke.io/v1")
        self.assertEqual(vllm_storage["kind"], "PodSnapshotStorageConfig")
        self.assertEqual(vllm_policy["apiVersion"], "podsnapshot.gke.io/v1")
        self.assertEqual(vllm_policy["kind"], "PodSnapshotPolicy")
        self.assertEqual(
            vllm_policy["spec"]["storageConfigName"],
            vllm_storage["metadata"]["name"],
        )
        self.assertEqual(vllm_policy["spec"]["snapshotScope"], "whole-pod")
        self.assertEqual(
            vllm_policy["spec"]["triggerConfig"]["postCheckpoint"], "resume"
        )

        # Verify GPU fallback vLLM workloads are gVisor PodSnapshot-ready
        vllm_selector = vllm_policy["spec"]["selector"]["matchLabels"]
        for rel in (
            "manifests/reasoning/lws-gpu-fallback.yaml",
            "manifests/fast/deployment-gpu-fallback.yaml",
        ):
            doc = yaml.safe_load((SERVING_DIR / rel).read_text(encoding="utf-8"))
            if doc["kind"] == "LeaderWorkerSet":
                tmpl = doc["spec"]["leaderWorkerTemplate"]["leaderTemplate"]
            else:
                tmpl = doc["spec"]["template"]
            self.assertEqual(tmpl["spec"].get("runtimeClassName"), "gvisor")
            self.assertIs(tmpl["spec"].get("enableServiceLinks"), False)
            labels = tmpl["metadata"]["labels"]
            for k, v in vllm_selector.items():
                self.assertEqual(labels.get(k), v)
            cmd_str = " ".join(tmpl["spec"]["containers"][0]["command"])
            self.assertIn("/proc/gvisor/checkpoint", cmd_str)

        # 2. Verify Agent Substrate PodSnapshotStorageConfig & PodSnapshotPolicy
        agent_storage = yaml.safe_load(
            (AGENTIC_DIR / "podsnapshot-storage-config.yaml").read_text(
                encoding="utf-8"
            )
        )
        agent_policy = yaml.safe_load(
            (AGENTIC_DIR / "podsnapshot-policy.yaml").read_text(encoding="utf-8")
        )
        self.assertEqual(agent_storage["apiVersion"], "podsnapshot.gke.io/v1")
        self.assertEqual(agent_storage["kind"], "PodSnapshotStorageConfig")
        self.assertEqual(agent_policy["apiVersion"], "podsnapshot.gke.io/v1")
        self.assertEqual(agent_policy["kind"], "PodSnapshotPolicy")
        self.assertEqual(
            agent_policy["spec"]["storageConfigName"],
            agent_storage["metadata"]["name"],
        )
        self.assertEqual(
            agent_policy["spec"]["selector"]["matchLabels"],
            {"workload": "substrate-agent", "sandbox.gke.io/runtime": "gvisor"},
        )
        self.assertEqual(agent_policy["spec"]["snapshotScope"], "whole-pod")

    def test_gmp_pod_monitoring_for_vllm_and_epp(self) -> None:
        pm_docs = _load_yaml_docs(
            [SERVING_DIR / "manifests/monitoring/pod-monitoring.yaml"]
        )
        self.assertEqual(len(pm_docs), 2)
        by_name = {doc["metadata"]["name"]: doc for doc in pm_docs}
        self.assertIn("vllm-serving-pod-monitoring", by_name)
        self.assertIn("epp-scheduler-pod-monitoring", by_name)

        vllm_pm = by_name["vllm-serving-pod-monitoring"]
        self.assertEqual(vllm_pm["apiVersion"], "monitoring.googleapis.com/v1")
        self.assertEqual(vllm_pm["kind"], "PodMonitoring")
        self.assertEqual(
            vllm_pm["spec"]["selector"]["matchLabels"], {"llm-d.ai/role": "decode"}
        )
        self.assertEqual(vllm_pm["spec"]["endpoints"][0]["port"], "http")
        self.assertEqual(vllm_pm["spec"]["endpoints"][0]["path"], "/metrics")

        epp_pm = by_name["epp-scheduler-pod-monitoring"]
        self.assertEqual(
            epp_pm["spec"]["selector"]["matchLabels"],
            {"app.kubernetes.io/component": "endpoint-picker"},
        )
        self.assertEqual(epp_pm["spec"]["endpoints"][0]["port"], "metrics")
        self.assertEqual(epp_pm["spec"]["endpoints"][0]["path"], "/metrics")

    @unittest.skipUnless(shutil.which("kubectl"), "kubectl not available")
    def test_kustomize_renders_default_and_custom_namespaces(self) -> None:
        tiered_km_dir = (
            REPO_ROOT
            / "platforms/gke/base/use-cases/inference-ref-arch"
            / "kubernetes-manifests/tiered-llm-serving"
        )
        with tempfile.TemporaryDirectory() as tmpdir:
            tmp = Path(tmpdir)
            tmp_serving = tmp / "serving"
            shutil.copytree(SERVING_DIR, tmp_serving)
            (tmp_serving / "runtime.env").write_text(
                "REASONING_MODEL=deepseek-ai/DeepSeek-V4-Pro\n"
                "FAST_MODEL=google/gemma-4-31b-it\n"
                "MODEL_BUCKET_NAME=test-models\n"
                "PALLAS_CACHE_BUCKET_NAME=test-pallas\n"
                "VLLM_SNAPSHOTS_BUCKET_NAME=test-vllm-snaps\n",
                encoding="utf-8",
            )
            (tmp_serving / "hf-token-secrets.yaml").write_text(
                '- resourceName: "projects/test-proj/secrets/hf-token/versions/latest"\n'
                '  path: "token"\n'
                '- resourceName: "projects/test-proj/secrets/hf-token/versions/latest"\n'
                '  path: "HF_TOKEN"\n',
                encoding="utf-8",
            )
            serving_docs = _kustomize_render(tmp_serving)
            self.assertGreaterEqual(len(serving_docs), 32)
            for doc in serving_docs:
                if doc["kind"] == "Namespace":
                    self.assertEqual(doc["metadata"]["name"], "llm-inference")
                elif doc["kind"] == "PodSnapshotStorageConfig":
                    self.assertNotIn("namespace", doc["metadata"])
                else:
                    self.assertEqual(doc["metadata"]["namespace"], "llm-inference")

            tmp_agentic = tmp / "agentic"
            shutil.copytree(AGENTIC_DIR, tmp_agentic)
            (tmp_agentic / "namespace.env").write_text(
                "AGENT_SUBSTRATE_NAMESPACE=agent-substrate\n"
                "AGENT_SNAPSHOTS_BUCKET=test-agent-snaps\n",
                encoding="utf-8",
            )
            agentic_docs = _kustomize_render(tmp_agentic)
            self.assertEqual(len(agentic_docs), 7)
            for doc in agentic_docs:
                if doc["kind"] == "Namespace":
                    self.assertEqual(doc["metadata"]["name"], "agent-substrate")
                elif doc["kind"] == "PodSnapshotStorageConfig":
                    self.assertNotIn("namespace", doc["metadata"])
                else:
                    self.assertEqual(doc["metadata"]["namespace"], "agent-substrate")

            tmp_tiered = tmp / "tiered-llm-serving"
            shutil.copytree(tiered_km_dir, tmp_tiered)
            (tmp_tiered / "base/deployment.env").write_text(
                "INFERENCE_KUBERNETES_NAMESPACE=llm-inference\n"
                "INFERENCE_KUBERNETES_SERVICE_ACCOUNT=llm-inference-sa\n"
                "MODEL_BUCKET_NAME=test-models\n"
                "REASONING_MODEL=deepseek-ai/DeepSeek-V4-Pro\n"
                "FAST_MODEL=google/gemma-4-31b-it\n"
                "INFERENCE_GATEWAY_URL=http://10.128.0.16\n"
                "GEMINI_DECISIONS_API_URL=\n"
                "EXTERNAL_GATEWAY_ADDRESS_NAME=test-router-ip\n"
                "EXTERNAL_GATEWAY_SSL_CERT_NAME=test-router-cert\n"
                "EXTERNAL_GATEWAY_HOSTNAME=llm-router.test.endpoints.test-proj.cloud.goog\n",
                encoding="utf-8",
            )
            for subdir in ("adaptive-model-router", "external-gateway"):
                rendered = _kustomize_render(tmp_tiered / subdir)
                self.assertGreaterEqual(len(rendered), 4)
                for doc in rendered:
                    self.assertEqual(doc["metadata"]["namespace"], "llm-inference")

            # Verify custom namespace override on the temporary serving copy.
            cm_path = tmp_serving / "manifests/base/configmap-runtime.yaml"
            cm_path.write_text(
                cm_path.read_text(encoding="utf-8").replace(
                    'INFERENCE_NAMESPACE: "llm-inference"',
                    'INFERENCE_NAMESPACE: "custom-llm-ns"',
                ),
                encoding="utf-8",
            )
            custom_docs = _kustomize_render(tmp_serving)
            for doc in custom_docs:
                if doc["kind"] == "Namespace":
                    self.assertEqual(doc["metadata"]["name"], "custom-llm-ns")
                elif doc["kind"] == "PodSnapshotStorageConfig":
                    self.assertNotIn("namespace", doc["metadata"])
                else:
                    self.assertEqual(doc["metadata"]["namespace"], "custom-llm-ns")
                if doc["kind"] == "RoleBinding":
                    self.assertEqual(doc["subjects"][0]["namespace"], "custom-llm-ns")


if __name__ == "__main__":
    unittest.main()
