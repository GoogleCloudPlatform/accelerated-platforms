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

"""Unit and manifest validation tests for KubeRay Prometheus/Grafana monitoring."""

import json
import pathlib
import re
import shutil
import subprocess
import tempfile
import unittest

import yaml

REPO_ROOT = pathlib.Path(__file__).resolve().parents[8]
KUBERAY_DIR = REPO_ROOT / "platforms/gke/base/core/workloads/kuberay"
DASHBOARDS_DIR = KUBERAY_DIR / "dashboards"
WORKLOAD_TEMPLATES_DIR = KUBERAY_DIR / "templates/workload"
MFT_DIR = (
    REPO_ROOT
    / "platforms/gke/base/use-cases/training-ref-arch/terraform/model_fine_tuning"
)
MFT_RAY_TEMPLATES_DIR = MFT_DIR / "templates/ray/ray-clusters"
CUSTOM_NAMESPACE = "custom-kuberay-ns"


def _render_simple_tftpl(
    path: pathlib.Path,
    replacements: dict[str, str],
    conditionals: dict[str, bool] | None = None,
) -> str:
    content = path.read_text(encoding="utf-8")
    if conditionals:
        for flag, enabled in conditionals.items():
            pattern = re.compile(
                rf"%\{{\s*if\s+{re.escape(flag)}\s*~\}}\n(.*?)%\{{\s*endif\s*~\}}\n",
                re.DOTALL,
            )
            content = pattern.sub(r"\1" if enabled else "", content)
    for key, value in replacements.items():
        content = content.replace(f"${{{key}}}", value)
    return content


def _render_kustomization_tftpl(
    *,
    cluster_autopilot_enabled: bool,
    install_kuberay_operator: bool,
    kuberay_monitoring_enabled: bool,
    namespace: str,
) -> str:
    """Renders kustomization.tftpl.yaml matching Terraform templatefile() logic."""
    lines = ["---"]
    if not cluster_autopilot_enabled:
        lines.extend(
            [
                "patches:",
                "  - path: patch/gke-managed-components-toleration.yaml",
                "    target:",
                "      group: apps",
                "      kind: Deployment",
                "      version: v1",
            ]
        )
    lines.append("resources:")
    if install_kuberay_operator:
        lines.append("  - manifests.yaml")
    if kuberay_monitoring_enabled:
        lines.extend(
            [
                "  - cluster-pod-monitoring.yaml",
                "  - gmp-frontend.yaml",
                "  - grafana.yaml",
                "",
                "configMapGenerator:",
                "  - name: kuberay-grafana-dashboard-default",
                f"    namespace: {namespace}",
                "    files:",
                "      - dashboards/default_grafana_dashboard.json",
                "  - name: kuberay-grafana-dashboard-data",
                f"    namespace: {namespace}",
                "    files:",
                "      - dashboards/data_grafana_dashboard.json",
            ]
        )
    return "\n".join(lines) + "\n"


class KubeRayMonitoringTests(unittest.TestCase):
    """Validates KubeRay GMP Prometheus & Grafana manifests, dashboards, and templates."""

    def test_grafana_dashboards_valid_and_match_ray_uid(self) -> None:
        expected = {
            "default_grafana_dashboard.json": "rayDefaultDashboard",
            "data_grafana_dashboard.json": "rayDataDashboard",
        }
        for filename, expected_uid in expected.items():
            dashboard_path = DASHBOARDS_DIR / filename
            self.assertTrue(dashboard_path.is_file(), f"Missing {dashboard_path}")
            data = json.loads(dashboard_path.read_text(encoding="utf-8"))
            self.assertEqual(data.get("uid"), expected_uid)
            panels = data.get("panels", [])
            self.assertGreater(len(panels), 0, f"{filename} must define panels")
            for panel in panels:
                self.assertEqual(panel["datasource"]["type"], "prometheus")
                self.assertEqual(panel["datasource"]["uid"], "${datasource}")
                self.assertGreater(len(panel.get("targets", [])), 0)

    def test_namespace_template_is_configurable(self) -> None:
        rendered = _render_simple_tftpl(
            KUBERAY_DIR / "templates/namespace-kuberay-operator.tftpl.yaml",
            {"namespace": CUSTOM_NAMESPACE},
        )
        ns = yaml.safe_load(rendered)
        self.assertEqual(ns["kind"], "Namespace")
        self.assertEqual(ns["metadata"]["name"], CUSTOM_NAMESPACE)

    def test_cluster_pod_monitoring_template_uses_configured_namespace(self) -> None:
        for install_operator in (True, False):
            with self.subTest(install_operator=install_operator):
                rendered = _render_simple_tftpl(
                    WORKLOAD_TEMPLATES_DIR / "cluster-pod-monitoring.tftpl.yaml",
                    {"namespace": CUSTOM_NAMESPACE},
                    conditionals={"install_kuberay_operator": install_operator},
                )
                docs = [doc for doc in yaml.safe_load_all(rendered) if doc]
                by_kind = {doc["kind"]: doc for doc in docs}
                self.assertIn("ClusterPodMonitoring", by_kind)

                cpm = by_kind["ClusterPodMonitoring"]
                self.assertEqual(cpm["apiVersion"], "monitoring.googleapis.com/v1")
                self.assertEqual(
                    cpm["spec"]["selector"]["matchLabels"],
                    {"ray.io/is-ray-node": "yes"},
                )
                self.assertEqual(cpm["spec"]["endpoints"][0]["port"], "metrics")
                self.assertEqual(cpm["spec"]["endpoints"][0]["path"], "/metrics")

                if install_operator:
                    self.assertIn("PodMonitoring", by_kind)
                    pm = by_kind["PodMonitoring"]
                    self.assertEqual(pm["metadata"]["namespace"], CUSTOM_NAMESPACE)
                    self.assertEqual(
                        pm["spec"]["selector"]["matchLabels"],
                        {"app.kubernetes.io/name": "kuberay-operator"},
                    )
                else:
                    self.assertNotIn("PodMonitoring", by_kind)

    def test_gmp_frontend_template(self) -> None:
        rendered = _render_simple_tftpl(
            WORKLOAD_TEMPLATES_DIR / "gmp-frontend.tftpl.yaml",
            {
                "cluster_project_id": "example-project",
                "gcp_service_account_email": "kuberay-mon@example-project.iam.gserviceaccount.com",
                "gmp_frontend_version": "0.19.4-gke.0",
                "ksa_name": "kuberay-gmp-frontend",
                "namespace": CUSTOM_NAMESPACE,
            },
        )
        self.assertNotIn("kuberay-operator", rendered)
        docs = [d for d in yaml.safe_load_all(rendered) if d]
        by_kind = {d["kind"]: d for d in docs}
        self.assertEqual(
            set(by_kind.keys()), {"ServiceAccount", "Deployment", "Service"}
        )
        for doc in docs:
            self.assertEqual(doc["metadata"]["namespace"], CUSTOM_NAMESPACE)

        sa = by_kind["ServiceAccount"]
        self.assertEqual(
            sa["metadata"]["annotations"]["iam.gke.io/gcp-service-account"],
            "kuberay-mon@example-project.iam.gserviceaccount.com",
        )

        deploy = by_kind["Deployment"]
        container = deploy["spec"]["template"]["spec"]["containers"][0]
        self.assertIn("--query.project-id=example-project", container["args"])
        self.assertIn("--web.listen-address=:9090", container["args"])
        sec = container["securityContext"]
        self.assertFalse(sec["allowPrivilegeEscalation"])
        self.assertTrue(sec["readOnlyRootFilesystem"])
        self.assertTrue(sec["runAsNonRoot"])
        self.assertEqual(sec["capabilities"]["drop"], ["ALL"])

    def test_grafana_template(self) -> None:
        rendered = _render_simple_tftpl(
            WORKLOAD_TEMPLATES_DIR / "grafana.tftpl.yaml",
            {
                "grafana_version": "11.5.2",
                "namespace": CUSTOM_NAMESPACE,
            },
        )
        self.assertNotIn("kuberay-operator", rendered)
        docs = [d for d in yaml.safe_load_all(rendered) if d]
        for doc in docs:
            self.assertEqual(doc["metadata"]["namespace"], CUSTOM_NAMESPACE)

        configmaps = {
            d["metadata"]["name"]: d["data"] for d in docs if d["kind"] == "ConfigMap"
        }
        grafana_ini = configmaps["kuberay-grafana-config"]["grafana.ini"]
        self.assertIn("allow_embedding = true", grafana_ini)
        self.assertIn("enabled = true", grafana_ini)
        self.assertIn("org_role = Viewer", grafana_ini)

        datasources = yaml.safe_load(
            configmaps["kuberay-grafana-provisioning"]["datasources.yaml"]
        )
        ds = datasources["datasources"][0]
        self.assertEqual(ds["name"], "Prometheus")
        self.assertEqual(ds["uid"], "prometheus")
        self.assertEqual(
            ds["url"],
            f"http://kuberay-gmp-frontend.{CUSTOM_NAMESPACE}.svc.cluster.local:9090",
        )
        self.assertTrue(ds["isDefault"])

        dashboards_cfg = yaml.safe_load(
            configmaps["kuberay-grafana-provisioning"]["dashboards.yaml"]
        )
        self.assertEqual(
            dashboards_cfg["providers"][0]["options"]["path"],
            "/etc/grafana/dashboards/ray",
        )

        deploy = next(d for d in docs if d["kind"] == "Deployment")
        container = deploy["spec"]["template"]["spec"]["containers"][0]
        mount_paths = {m["mountPath"] for m in container["volumeMounts"]}
        self.assertIn(
            "/etc/grafana/dashboards/ray/default_grafana_dashboard.json",
            mount_paths,
        )
        self.assertIn(
            "/etc/grafana/dashboards/ray/data_grafana_dashboard.json",
            mount_paths,
        )
        self.assertFalse(container["securityContext"]["allowPrivilegeEscalation"])
        self.assertTrue(container["securityContext"]["readOnlyRootFilesystem"])

    def test_kustomize_render_standard_and_autopilot(self) -> None:
        if shutil.which("kubectl") is None:
            self.skipTest("kubectl is not installed on PATH")

        for autopilot, install_operator, monitoring in [
            (False, True, True),
            (False, False, True),
            (True, False, True),
            (False, True, False),
        ]:
            with self.subTest(
                autopilot=autopilot,
                install_operator=install_operator,
                monitoring=monitoring,
            ):
                with tempfile.TemporaryDirectory() as tmpdir:
                    root = pathlib.Path(tmpdir)
                    shutil.copytree(WORKLOAD_TEMPLATES_DIR / "patch", root / "patch")
                    if install_operator:
                        (root / "manifests.yaml").write_text(
                            yaml.safe_dump(
                                {
                                    "apiVersion": "apps/v1",
                                    "kind": "Deployment",
                                    "metadata": {
                                        "name": "kuberay-operator",
                                        "namespace": CUSTOM_NAMESPACE,
                                    },
                                    "spec": {
                                        "selector": {
                                            "matchLabels": {
                                                "app.kubernetes.io/name": "kuberay-operator"
                                            }
                                        },
                                        "template": {
                                            "metadata": {
                                                "labels": {
                                                    "app.kubernetes.io/name": "kuberay-operator"
                                                }
                                            },
                                            "spec": {
                                                "containers": [
                                                    {
                                                        "name": "kuberay-operator",
                                                        "image": "quay.io/kuberay/operator:v1.6.1",
                                                    }
                                                ]
                                            },
                                        },
                                    },
                                }
                            ),
                            encoding="utf-8",
                        )
                    if monitoring:
                        (root / "cluster-pod-monitoring.yaml").write_text(
                            _render_simple_tftpl(
                                WORKLOAD_TEMPLATES_DIR
                                / "cluster-pod-monitoring.tftpl.yaml",
                                {"namespace": CUSTOM_NAMESPACE},
                                conditionals={
                                    "install_kuberay_operator": install_operator
                                },
                            ),
                            encoding="utf-8",
                        )
                        shutil.copytree(DASHBOARDS_DIR, root / "dashboards")
                        (root / "gmp-frontend.yaml").write_text(
                            _render_simple_tftpl(
                                WORKLOAD_TEMPLATES_DIR / "gmp-frontend.tftpl.yaml",
                                {
                                    "cluster_project_id": "example-project",
                                    "gcp_service_account_email": "sa@example-project.iam.gserviceaccount.com",
                                    "gmp_frontend_version": "0.19.4-gke.0",
                                    "ksa_name": "kuberay-gmp-frontend",
                                    "namespace": CUSTOM_NAMESPACE,
                                },
                            ),
                            encoding="utf-8",
                        )
                        (root / "grafana.yaml").write_text(
                            _render_simple_tftpl(
                                WORKLOAD_TEMPLATES_DIR / "grafana.tftpl.yaml",
                                {
                                    "grafana_version": "11.5.2",
                                    "namespace": CUSTOM_NAMESPACE,
                                },
                            ),
                            encoding="utf-8",
                        )
                    (root / "kustomization.yaml").write_text(
                        _render_kustomization_tftpl(
                            cluster_autopilot_enabled=autopilot,
                            install_kuberay_operator=install_operator,
                            kuberay_monitoring_enabled=monitoring,
                            namespace=CUSTOM_NAMESPACE,
                        ),
                        encoding="utf-8",
                    )

                    result = subprocess.run(
                        ["kubectl", "kustomize", str(root)],
                        capture_output=True,
                        check=True,
                        text=True,
                    )
                    docs = [d for d in yaml.safe_load_all(result.stdout) if d]
                    kinds = {d["kind"] for d in docs}
                    deployments = {
                        d["metadata"]["name"]: d
                        for d in docs
                        if d["kind"] == "Deployment"
                    }
                    for doc in docs:
                        if doc["kind"] != "ClusterPodMonitoring":
                            self.assertEqual(
                                doc["metadata"]["namespace"], CUSTOM_NAMESPACE
                            )

                    self.assertEqual(
                        "kuberay-operator" in deployments, install_operator
                    )

                    if monitoring:
                        self.assertIn("ClusterPodMonitoring", kinds)
                        self.assertIn("kuberay-gmp-frontend", deployments)
                        self.assertIn("kuberay-grafana", deployments)
                        grafana_volumes = {
                            v["name"]: v.get("configMap", {}).get("name", "")
                            for v in deployments["kuberay-grafana"]["spec"]["template"][
                                "spec"
                            ]["volumes"]
                        }
                        self.assertTrue(
                            grafana_volumes["ray-dashboard-default"].startswith(
                                "kuberay-grafana-dashboard-default-"
                            )
                        )
                        self.assertTrue(
                            grafana_volumes["ray-dashboard-data"].startswith(
                                "kuberay-grafana-dashboard-data-"
                            )
                        )
                    else:
                        self.assertNotIn("ClusterPodMonitoring", kinds)
                        self.assertNotIn("kuberay-grafana", deployments)

                    sample_deploy = next(iter(deployments.values()))
                    tolerations = sample_deploy["spec"]["template"]["spec"].get(
                        "tolerations", []
                    )
                    has_gke_toleration = any(
                        t.get("key") == "components.gke.io/gke-managed-components"
                        for t in tolerations
                    )
                    self.assertEqual(has_gke_toleration, not autopilot)

    def test_training_ref_arch_ray_cluster_templates_and_derived_urls(self) -> None:
        mft_vars = (MFT_DIR.parent / "_shared_config/mft_variables.tf").read_text(
            encoding="utf-8"
        )
        ray_tf = (MFT_DIR / "ray.tf").read_text(encoding="utf-8")

        self.assertNotIn(".kuberay-operator.svc", mft_vars)
        self.assertNotIn(".kuberay-operator.svc", ray_tf)
        self.assertIn("${var.kuberay_kubernetes_namespace}", ray_tf)
        self.assertIn("var.kuberay_monitoring_enabled", ray_tf)
        self.assertTrue((MFT_DIR / "_workloads_variables.tf").is_file())
        self.assertTrue((MFT_DIR / "_workloads.auto.tfvars").is_file())

        replacements = {
            "ray_grafana_host": f"http://kuberay-grafana.{CUSTOM_NAMESPACE}.svc.cluster.local:80",
            "ray_grafana_iframe_host": "http://localhost:3000",
            "ray_head_kubernetes_service_account": "ray-head-sa",
            "ray_prometheus_host": f"http://kuberay-gmp-frontend.{CUSTOM_NAMESPACE}.svc.cluster.local:9090",
            "ray_worker_kubernetes_service_account": "ray-worker-sa",
        }
        for variant in ("managed", "self-managed"):
            for monitoring_enabled in (True, False):
                with self.subTest(
                    variant=variant, monitoring_enabled=monitoring_enabled
                ):
                    rendered = _render_simple_tftpl(
                        MFT_RAY_TEMPLATES_DIR
                        / variant
                        / "ray-cluster-values.tftpl.yaml",
                        replacements,
                        conditionals={"kuberay_monitoring_enabled": monitoring_enabled},
                    )
                    values = yaml.safe_load(rendered)
                    env_map = {
                        e["name"]: e["value"] for e in values["head"]["containerEnv"]
                    }
                    if monitoring_enabled:
                        self.assertEqual(
                            values["head"]["rayStartParams"]["metrics-export-port"],
                            "8080",
                        )
                        self.assertEqual(
                            values["worker"]["rayStartParams"]["metrics-export-port"],
                            "8080",
                        )
                        self.assertEqual(
                            values["additionalWorkerGroups"]["gpul4x2"][
                                "rayStartParams"
                            ]["metrics-export-port"],
                            "8080",
                        )
                        self.assertEqual(
                            env_map["RAY_PROMETHEUS_HOST"],
                            replacements["ray_prometheus_host"],
                        )
                        self.assertEqual(env_map["RAY_PROMETHEUS_NAME"], "Prometheus")
                        self.assertEqual(
                            env_map["RAY_GRAFANA_HOST"],
                            replacements["ray_grafana_host"],
                        )
                        self.assertEqual(
                            env_map["RAY_GRAFANA_IFRAME_HOST"],
                            replacements["ray_grafana_iframe_host"],
                        )
                        self.assertEqual(env_map["RAY_GRAFANA_ORG_ID"], "1")
                    else:
                        self.assertNotIn(
                            "metrics-export-port",
                            values["head"]["rayStartParams"],
                        )
                        self.assertNotIn(
                            "metrics-export-port",
                            values["worker"]["rayStartParams"],
                        )
                        self.assertNotIn(
                            "metrics-export-port",
                            values["additionalWorkerGroups"]["gpul4x2"][
                                "rayStartParams"
                            ],
                        )
                        for key in (
                            "RAY_PROMETHEUS_HOST",
                            "RAY_PROMETHEUS_NAME",
                            "RAY_GRAFANA_HOST",
                            "RAY_GRAFANA_IFRAME_HOST",
                            "RAY_GRAFANA_ORG_ID",
                        ):
                            self.assertNotIn(key, env_map)

    def test_shared_kuberay_variables_wired(self) -> None:
        workloads_vars = (
            REPO_ROOT / "platforms/gke/base/_shared_config/workloads_variables.tf"
        ).read_text(encoding="utf-8")
        init_local_file = (
            REPO_ROOT / "platforms/gke/base/core/initialize/local_file.tf"
        ).read_text(encoding="utf-8")
        kuberay_tf = (KUBERAY_DIR / "main.tf").read_text(encoding="utf-8") + (
            KUBERAY_DIR / "iam.tf"
        ).read_text(encoding="utf-8")

        declared = re.findall(r'variable\s+"(kuberay_[^"]+)"', workloads_vars)
        self.assertGreaterEqual(len(declared), 7)
        for var_name in declared:
            self.assertIn(
                f"var.{var_name}",
                init_local_file,
                f"{var_name} missing from core/initialize/local_file.tf",
            )
            self.assertIn(
                f"var.{var_name}",
                kuberay_tf,
                f"{var_name} is unused in core/workloads/kuberay/",
            )


if __name__ == "__main__":
    unittest.main()
