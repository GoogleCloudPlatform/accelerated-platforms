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
CCC_DIR = REPO_ROOT / "platforms/gke/base/core/custom_compute_class/templates/manifests"
# TPU primary pools: strict classes that never scale up outside their priorities.
STRICT_TPU_CCC_FILES = [
    CCC_DIR / "tpu/v6e/custom-compute-tpu-v6e-8x8-strict.yaml",
    CCC_DIR / "tpu/v6e/custom-compute-tpu-v6e-2x2-strict.yaml",
]
# GPU fallback pools: NVIDIA RTX PRO 6000 96GB (fast) & H100 80GB (reasoning).
GPU_FALLBACK_CCC_FILES = [
    CCC_DIR / "gpu/rtx-pro-6000-96gb/custom-compute-gpu-rtx-pro-6000-96gb-x1.yaml",
    CCC_DIR / "gpu/h100-80gb/custom-compute-gpu-h100-80gb-high-x8.yaml",
]
CCC_FILES = STRICT_TPU_CCC_FILES + GPU_FALLBACK_CCC_FILES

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
        yaml_files = [
            f
            for f in (
                list(SERVING_DIR.rglob("*.yaml"))
                + list(AGENTIC_DIR.rglob("*.yaml"))
                + CCC_FILES
            )
            if f.name != "hf-token-secrets.yaml"
        ]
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
            if ccc_file in STRICT_TPU_CCC_FILES:
                self.assertEqual(
                    spec.get("whenUnsatisfiable"),
                    "DoNotScaleUp",
                    f"whenUnsatisfiable must be DoNotScaleUp for {name}",
                )
            self.assertGreaterEqual(len(spec.get("priorities", [])), 2)
        self.assertEqual(
            ccc_names,
            {
                "tpu-v6e-8x8-strict",
                "tpu-v6e-2x2-strict",
                "gpu-rtx-pro-6000-96gb-x1",
                "gpu-h100-80gb-high-x8",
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
                is_snapshot_pod = labels.get("llm-d.ai/pod-snapshot") == "enabled"
                required_probes = (
                    ("startupProbe", "readinessProbe")
                    if is_snapshot_pod
                    else ("startupProbe", "readinessProbe", "livenessProbe")
                )
                for probe in required_probes:
                    http_get = container.get(probe, {}).get("httpGet", {})
                    self.assertEqual(http_get.get("path"), "/health")
                    self.assertEqual(http_get.get("port"), 8000)
                if is_snapshot_pod:
                    self.assertNotIn(
                        "livenessProbe",
                        container,
                        f"Pod-Snapshot workload {name} must omit livenessProbe",
                    )
                    env_map = {
                        e["name"]: e.get("value") for e in container.get("env", [])
                    }
                    self.assertEqual(
                        env_map.get("VLLM_HOST_IP"),
                        "127.0.0.1",
                        f"Pod-Snapshot workload {name} must set VLLM_HOST_IP=127.0.0.1",
                    )

                cmd_text = " ".join(container.get("command", []))
                if "pip install" in cmd_text:
                    self.assertIn(
                        "--require-hashes",
                        cmd_text,
                        f"Workload {name} runtime pip install must use --require-hashes",
                    )

                # Verify CSI volumes are NOT mounted on Pod-Snapshot-enabled pods
                # (GKE Pod Snapshots do not support CSI volumes), while non-snapshot
                # pods use Secret Manager CSI (no hardcoded HF token).
                volumes = {v["name"]: v for v in tmpl["spec"].get("volumes", [])}
                volume_mounts = {m["name"] for m in container.get("volumeMounts", [])}
                if is_snapshot_pod:
                    self.assertNotIn("hf-token-csi", volumes)
                    self.assertNotIn("hf-token-csi", volume_mounts)
                    self.assertFalse(
                        any("csi" in v for v in volumes.values()),
                        f"Pod-Snapshot-enabled workload {name} must not mount CSI volumes",
                    )
                else:
                    self.assertIn("hf-token-csi", volumes)
                    self.assertIn("hf-token-csi", volume_mounts)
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
            rules = route["spec"]["rules"]
            self.assertEqual(len(rules), 2)
            override_rule, primary_rule = rules[0], rules[1]
            override_paths = {m["path"]["value"] for m in override_rule["matches"]}
            self.assertIn("/v1/chat/completions", override_paths)
            self.assertIn("/v1/completions", override_paths)
            self.assertEqual(len(override_rule["backendRefs"]), 1)
            self.assertEqual(override_rule["backendRefs"][0]["weight"], 100)
            self.assertEqual(len(primary_rule["backendRefs"]), 1)
            self.assertEqual(primary_rule["backendRefs"][0]["weight"], 100)
            self.assertIn("tpu", primary_rule["backendRefs"][0]["name"])
            for rule in rules:
                for ref in rule["backendRefs"]:
                    if ref["kind"] == "InferencePool":
                        self.assertIn(ref["name"], inference_pools)

        # Verify both fast-tier pools enforce the same --max-model-len=16384.
        fast_tpu = yaml.safe_load(
            (SERVING_DIR / "manifests/fast/lws-tpu-v6e.yaml").read_text(
                encoding="utf-8"
            )
        )
        fast_gpu = yaml.safe_load(
            (SERVING_DIR / "manifests/fast/deployment-gpu-fallback.yaml").read_text(
                encoding="utf-8"
            )
        )
        fast_tpu_cmd = " ".join(
            fast_tpu["spec"]["leaderWorkerTemplate"]["workerTemplate"]["spec"][
                "containers"
            ][0]["command"]
        )
        fast_gpu_cmd = " ".join(
            fast_gpu["spec"]["template"]["spec"]["containers"][0]["command"]
        )
        self.assertIn("--max-model-len=16384", fast_tpu_cmd)
        self.assertIn("--max-model-len=16384", fast_gpu_cmd)

    def test_epp_high_availability_and_pdbs(self) -> None:
        epp_docs = _load_yaml_docs(
            [
                SERVING_DIR / "manifests/gateway/epp-deployments.yaml",
                SERVING_DIR / "manifests/gateway/pdb.yaml",
            ]
        )
        epp_deployments = {
            d["metadata"]["name"]: d for d in epp_docs if d["kind"] == "Deployment"
        }
        epp_pdbs = {
            d["spec"]["selector"]["matchLabels"]["app"]: d
            for d in epp_docs
            if d["kind"] == "PodDisruptionBudget"
        }
        self.assertEqual(
            set(epp_deployments.keys()),
            {
                "reasoning-tpu-epp",
                "reasoning-gpu-epp",
                "fast-tpu-epp",
                "fast-gpu-epp",
            },
        )
        for name, dep in epp_deployments.items():
            self.assertGreaterEqual(dep["spec"]["replicas"], 2)
            self.assertIn(name, epp_pdbs)
            self.assertEqual(epp_pdbs[name]["spec"]["minAvailable"], 1)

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

        # Verify single-node fast GPU fallback is gVisor PodSnapshot-ready
        vllm_selector = vllm_policy["spec"]["selector"]["matchLabels"]
        fast_gpu = yaml.safe_load(
            (SERVING_DIR / "manifests/fast/deployment-gpu-fallback.yaml").read_text(
                encoding="utf-8"
            )
        )
        tmpl = fast_gpu["spec"]["template"]
        self.assertEqual(tmpl["spec"].get("runtimeClassName"), "gvisor")
        self.assertIs(tmpl["spec"].get("enableServiceLinks"), False)
        labels = tmpl["metadata"]["labels"]
        for k, v in vllm_selector.items():
            self.assertEqual(labels.get(k), v)
        cmd_str = " ".join(tmpl["spec"]["containers"][0]["command"])
        self.assertIn("/proc/gvisor/checkpoint", cmd_str)

        # Verify multi-node reasoning GPU fallback does NOT enable gVisor snapshots
        reasoning_gpu = yaml.safe_load(
            (SERVING_DIR / "manifests/reasoning/lws-gpu-fallback.yaml").read_text(
                encoding="utf-8"
            )
        )
        leader_tmpl = reasoning_gpu["spec"]["leaderWorkerTemplate"]["leaderTemplate"]
        self.assertIsNone(leader_tmpl["spec"].get("runtimeClassName"))
        self.assertNotIn("llm-d.ai/pod-snapshot", leader_tmpl["metadata"]["labels"])
        leader_cmd = " ".join(leader_tmpl["spec"]["containers"][0]["command"])
        self.assertNotIn("/proc/gvisor/checkpoint", leader_cmd)

        # Verify orphaned cilium-networkpolicy.yaml is removed
        self.assertFalse((AGENTIC_DIR / "cilium-networkpolicy.yaml").exists())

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
        self.assertEqual(
            agent_storage["spec"]["snapshotStorageConfig"]["gcs"].get("tokenSource"),
            "federatedP4SA",
        )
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
                "INFERENCE_NAMESPACE=custom-llm-ns\n"
                "PROXY_SUBNET_CIDR=10.240.0.0/23\n"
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
            self.assertGreaterEqual(len(serving_docs), 36)
            for doc in serving_docs:
                if doc["kind"] == "Namespace":
                    self.assertEqual(doc["metadata"]["name"], "custom-llm-ns")
                elif doc["kind"] == "PodSnapshotStorageConfig":
                    self.assertNotIn("namespace", doc["metadata"])
                else:
                    self.assertEqual(doc["metadata"]["namespace"], "custom-llm-ns")
                if doc["kind"] == "RoleBinding":
                    self.assertEqual(doc["subjects"][0]["namespace"], "custom-llm-ns")

            # Verify model-server ingress NetworkPolicy selects all leaders & workers,
            # allows unrestricted pod-to-pod traffic, and takes the proxy CIDR from config
            model_nps = [
                d
                for d in serving_docs
                if d["kind"] == "NetworkPolicy"
                and d["metadata"]["name"] == "llm-model-servers-ingress"
            ]
            self.assertEqual(len(model_nps), 1)
            model_np = model_nps[0]
            model_np_text = yaml.safe_dump(model_np)
            self.assertIn("10.240.0.0/23", model_np_text)
            self.assertNotIn("10.128.0.0/9", model_np_text)
            self.assertNotIn("10.128.16.0/23", model_np_text)

            def _selector_matches(selector: dict, labels: dict) -> bool:
                for k, v in selector.get("matchLabels", {}).items():
                    if labels.get(k) != v:
                        return False
                for expr in selector.get("matchExpressions", []):
                    key = expr["key"]
                    op = expr["operator"]
                    if op == "Exists" and key not in labels:
                        return False
                    if op == "In" and labels.get(key) not in expr.get("values", []):
                        return False
                return True

            pod_to_pod_rule = model_np["spec"]["ingress"][3]
            self.assertNotIn("ports", pod_to_pod_rule)
            pod_to_pod_selector = pod_to_pod_rule["from"][0]["podSelector"]

            model_templates: list[tuple[str, dict]] = []
            for doc in serving_docs:
                kind = doc["kind"]
                name = doc["metadata"]["name"]
                if kind == "LeaderWorkerSet":
                    lwt = doc["spec"]["leaderWorkerTemplate"]
                    if "leaderTemplate" in lwt:
                        model_templates.append(
                            (
                                f"{name}/leader",
                                lwt["leaderTemplate"]["metadata"]["labels"],
                            )
                        )
                    if "workerTemplate" in lwt:
                        model_templates.append(
                            (
                                f"{name}/worker",
                                lwt["workerTemplate"]["metadata"]["labels"],
                            )
                        )
                elif kind == "Deployment" and "epp" not in name:
                    model_templates.append(
                        (name, doc["spec"]["template"]["metadata"]["labels"])
                    )

            self.assertEqual(len(model_templates), 6)
            for tmpl_name, labels in model_templates:
                self.assertTrue(
                    _selector_matches(model_np["spec"]["podSelector"], labels),
                    f"llm-model-servers-ingress podSelector missed {tmpl_name}",
                )
                self.assertTrue(
                    _selector_matches(pod_to_pod_selector, labels),
                    f"llm-model-servers-ingress pod-to-pod rule missed {tmpl_name}",
                )

            tmp_agentic = tmp / "agentic"
            shutil.copytree(AGENTIC_DIR, tmp_agentic)
            (tmp_agentic / "namespace.env").write_text(
                "AGENT_SUBSTRATE_NAMESPACE=custom-agent-ns\n"
                "AGENT_SNAPSHOTS_BUCKET=test-agent-snaps\n"
                "INFERENCE_KUBERNETES_NAMESPACE=custom-llm-ns\n"
                "INTERNAL_GATEWAY_IP=10.200.0.42\n"
                "INTERNAL_GATEWAY_CIDR=10.200.0.42/32\n"
                "OPENAI_BASE_URL=http://adaptive-model-router.custom-llm-ns.svc.cluster.local:8080/v1\n"
                "INFERENCE_GATEWAY_URL=http://10.200.0.42/v1\n",
                encoding="utf-8",
            )
            (tmp_agentic / "mcp-config.json").write_text(
                '{"openai_base_url": "http://adaptive-model-router.custom-llm-ns.svc.cluster.local:8080/v1",'
                ' "inference_gateway_url": "http://10.200.0.42/v1"}\n',
                encoding="utf-8",
            )
            agentic_docs = _kustomize_render(tmp_agentic)
            self.assertEqual(len(agentic_docs), 7)
            for doc in agentic_docs:
                if doc["kind"] == "Namespace":
                    self.assertEqual(doc["metadata"]["name"], "custom-agent-ns")
                elif doc["kind"] == "PodSnapshotStorageConfig":
                    self.assertNotIn("namespace", doc["metadata"])
                else:
                    self.assertEqual(doc["metadata"]["namespace"], "custom-agent-ns")

            # Assert deployed NetworkPolicy enforces default-deny egress & custom wiring
            agent_np = next(d for d in agentic_docs if d["kind"] == "NetworkPolicy")
            self.assertEqual(agent_np["spec"]["policyTypes"], ["Egress"])
            egress_rules = agent_np["spec"]["egress"]
            self.assertEqual(len(egress_rules), 3)
            self.assertEqual(
                egress_rules[1]["to"][0]["namespaceSelector"]["matchLabels"][
                    "kubernetes.io/metadata.name"
                ],
                "custom-llm-ns",
            )
            self.assertEqual(
                egress_rules[2]["to"][0]["ipBlock"]["cidr"],
                "10.200.0.42/32",
            )
            rendered_np_text = yaml.safe_dump(agent_np)
            self.assertNotIn("169.254.169.254", rendered_np_text)
            self.assertNotIn("0.0.0.0/0", rendered_np_text)
            self.assertNotIn("10.128.0.16", rendered_np_text)
            self.assertNotIn("llm-inference", rendered_np_text)

            # Assert placeholder actor env vars and pinned images
            actor_dep = next(d for d in agentic_docs if d["kind"] == "Deployment")
            containers = {
                c["name"]: c
                for c in actor_dep["spec"]["template"]["spec"]["containers"]
            }
            self.assertNotEqual(
                containers["antigravity-actor"]["image"], "python:3.12-slim"
            )
            self.assertNotEqual(
                containers["headless-chrome"]["image"],
                "chromedp/headless-shell:stable",
            )
            env_map = {
                e["name"]: e["value"] for e in containers["antigravity-actor"]["env"]
            }
            self.assertEqual(
                env_map["OPENAI_BASE_URL"],
                "http://adaptive-model-router.custom-llm-ns.svc.cluster.local:8080/v1",
            )
            self.assertEqual(
                env_map["INFERENCE_GATEWAY_URL"],
                "http://10.200.0.42/v1",
            )

            tmp_tiered = tmp / "tiered-llm-serving"
            shutil.copytree(tiered_km_dir, tmp_tiered)
            (tmp_tiered / "base/deployment.env").write_text(
                "INFERENCE_KUBERNETES_NAMESPACE=custom-llm-ns\n"
                "INFERENCE_KUBERNETES_SERVICE_ACCOUNT=llm-inference-sa\n"
                "AGENT_SUBSTRATE_NAMESPACE=custom-agent-ns\n"
                "MODEL_BUCKET_NAME=test-models\n"
                "REASONING_MODEL=deepseek-ai/DeepSeek-V4-Pro\n"
                "FAST_MODEL=google/gemma-4-31b-it\n"
                "INFERENCE_GATEWAY_URL=http://10.200.0.42\n"
                "GEMINI_DECISIONS_API_URL=\n"
                "EXTERNAL_GATEWAY_ADDRESS_NAME=test-router-ip\n"
                "EXTERNAL_GATEWAY_SSL_CERT_NAME=test-router-cert\n"
                "EXTERNAL_GATEWAY_HOSTNAME=llm-router.test.endpoints.test-proj.cloud.goog\n",
                encoding="utf-8",
            )
            router_docs = _kustomize_render(tmp_tiered / "adaptive-model-router")
            self.assertGreaterEqual(len(router_docs), 6)
            for doc in router_docs:
                self.assertEqual(doc["metadata"]["namespace"], "custom-llm-ns")
            router_np = next(d for d in router_docs if d["kind"] == "NetworkPolicy")
            self.assertEqual(
                router_np["spec"]["ingress"][0]["from"][0]["namespaceSelector"][
                    "matchLabels"
                ]["kubernetes.io/metadata.name"],
                "custom-agent-ns",
            )
            router_pdb = next(
                d for d in router_docs if d["kind"] == "PodDisruptionBudget"
            )
            self.assertEqual(router_pdb["spec"]["minAvailable"], 1)

            ext_docs = _kustomize_render(tmp_tiered / "external-gateway")
            self.assertGreaterEqual(len(ext_docs), 4)
            for doc in ext_docs:
                self.assertEqual(doc["metadata"]["namespace"], "custom-llm-ns")

    def test_terraform_output_names_match_scripts_and_guide(self) -> None:
        outputs_tf = (SERVING_DIR / "terraform/outputs.tf").read_text(encoding="utf-8")
        declared_outputs = set(re.findall(r'output\s+"([^"]+)"', outputs_tf))
        self.assertTrue(declared_outputs)

        sources = [
            SERVING_DIR / "deploy-tiered-llm.sh",
            SERVING_DIR / "teardown-tiered-llm.sh",
            SERVING_DIR / "deployment_test.sh",
            REPO_ROOT / "docs/platforms/gke/base/use-cases/inference-ref-arch/"
            "tiered-llm-serving/README.md",
        ]
        output_ref_re = re.compile(
            r"terraform(?:\s+-chdir=[^\s]+)?\s+output\s+-raw\s+([a-zA-Z0-9_]+)"
        )
        found_refs = 0
        for src in sources:
            text = src.read_text(encoding="utf-8")
            for match in output_ref_re.finditer(text):
                found_refs += 1
                name = match.group(1)
                self.assertIn(
                    name,
                    declared_outputs,
                    f"{src.name} references undeclared Terraform output '{name}'",
                )
        self.assertGreaterEqual(found_refs, 15)


if __name__ == "__main__":
    unittest.main()
