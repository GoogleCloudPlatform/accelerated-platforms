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
"""Unit tests for scripts/llmd_flow_control.py."""

import pathlib
import sys
import unittest

import yaml

SCRIPTS_DIR = pathlib.Path(__file__).resolve().parent.parent / "scripts"
sys.path.insert(0, str(SCRIPTS_DIR))

import llmd_flow_control  # noqa: E402


def _sample_values():
    epp_cfg = {
        "apiVersion": "llm-d.ai/v1",
        "kind": "EndpointPickerConfig",
        "plugins": [{"type": "prefix-cache-affinity-filter"}],
        "schedulingProfiles": [
            {
                "name": "default",
                "plugins": [{"pluginRef": "prefix-cache-affinity-filter"}],
            }
        ],
    }
    return {
        "router": {
            "epp": {
                "pluginsConfigFile": "ob.yaml",
                "pluginsCustomConfig": {"ob.yaml": yaml.safe_dump(epp_cfg)},
            }
        }
    }


class TestLlmdFlowControl(unittest.TestCase):
    def test_enables_flow_control_preserving_scheduling(self):
        values = _sample_values()
        out = llmd_flow_control.enable_flow_control(values, 32, 500, "30s")
        cfg = yaml.safe_load(out["router"]["epp"]["pluginsCustomConfig"]["ob.yaml"])
        self.assertIn("flowControl", cfg["featureGates"])
        self.assertEqual(cfg["flowControl"]["maxRequests"], "500")
        self.assertEqual(cfg["flowControl"]["defaultRequestTTL"], "30s")
        self.assertEqual(cfg["schedulingProfiles"][0]["name"], "default")
        detectors = [p for p in cfg["plugins"] if p["type"] == "concurrency-detector"]
        self.assertEqual(len(detectors), 1)
        self.assertEqual(detectors[0]["parameters"]["maxConcurrency"], 32)

    def test_rejects_already_configured(self):
        values = _sample_values()
        llmd_flow_control.enable_flow_control(values, 32, 500, "30s")
        with self.assertRaises(ValueError):
            llmd_flow_control.enable_flow_control(values, 32, 500, "30s")

    def test_rejects_non_positive_limits(self):
        with self.assertRaises(ValueError):
            llmd_flow_control.enable_flow_control(_sample_values(), 0, 500, "30s")


if __name__ == "__main__":
    unittest.main()
