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
"""Unit tests for scripts/patch_router_ha.py."""

import copy
import pathlib
import sys
import unittest

SCRIPTS_DIR = pathlib.Path(__file__).resolve().parent.parent / "scripts"
sys.path.insert(0, str(SCRIPTS_DIR))

import patch_router_ha  # noqa: E402


def _sample_docs(release="optimized-baseline"):
    return [
        {
            "apiVersion": "apps/v1",
            "kind": "Deployment",
            "metadata": {"name": f"{release}-proxy"},
            "spec": {
                "replicas": 2,
                "selector": {"matchLabels": {"llm-d-router-proxy": f"{release}-proxy"}},
                "template": {
                    "spec": {
                        "containers": [
                            {
                                "name": "envoy-proxy",
                                "lifecycle": {"preStop": {"sleep": {"seconds": 5}}},
                            }
                        ]
                    }
                },
            },
        },
        {
            "apiVersion": "apps/v1",
            "kind": "StatefulSet",
            "metadata": {"name": f"{release}-epp"},
            "spec": {
                "replicas": 2,
                "selector": {"matchLabels": {"llm-d-router-gateway": f"{release}-epp"}},
                "template": {"spec": {"containers": [{"name": "epp"}]}},
            },
        },
    ]


class TestPatchRouterHa(unittest.TestCase):
    def test_patches_proxy_and_epp(self):
        docs = _sample_docs()
        out = patch_router_ha.patch_router_docs(
            docs, "optimized-baseline", "llm-mr-router", 20
        )
        proxy_spec = out[0]["spec"]["template"]["spec"]
        epp_spec = out[1]["spec"]["template"]["spec"]
        self.assertEqual(proxy_spec["priorityClassName"], "llm-mr-router")
        self.assertEqual(epp_spec["priorityClassName"], "llm-mr-router")
        self.assertEqual(
            proxy_spec["topologySpreadConstraints"][0]["topologyKey"],
            "topology.kubernetes.io/zone",
        )
        self.assertEqual(
            epp_spec["topologySpreadConstraints"][0]["labelSelector"]["matchLabels"],
            {"llm-d-router-gateway": "optimized-baseline-epp"},
        )
        self.assertEqual(
            proxy_spec["containers"][0]["lifecycle"]["preStop"]["sleep"]["seconds"],
            20,
        )

    def test_missing_statefulset_fails_fast(self):
        docs = [copy.deepcopy(_sample_docs()[0])]
        with self.assertRaises(ValueError):
            patch_router_ha.patch_router_docs(
                docs, "optimized-baseline", "llm-mr-router", 20
            )

    def test_missing_envoy_container_fails_fast(self):
        docs = _sample_docs()
        docs[0]["spec"]["template"]["spec"]["containers"][0]["name"] = "other"
        with self.assertRaises(ValueError):
            patch_router_ha.patch_router_docs(
                docs, "optimized-baseline", "llm-mr-router", 20
            )


if __name__ == "__main__":
    unittest.main()
