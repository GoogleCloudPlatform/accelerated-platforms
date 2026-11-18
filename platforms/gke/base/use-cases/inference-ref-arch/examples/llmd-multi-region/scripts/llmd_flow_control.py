#!/usr/bin/env python3
#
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
"""Enables llm-d EPP flow control in a pinned guide's router values file.

Adds the flowControl feature gate, a concurrency-detector saturation detector,
round-robin fairness and FCFS ordering policies, and one priority band to the
guide's EndpointPickerConfig, keeping its scheduling plugins and profiles
unchanged.

Usage: llmd_flow_control.py <guide.values.yaml> <max_concurrency> <max_requests> <request_ttl>
"""

import sys

import yaml

FAIRNESS = "round-robin-fairness-policy"
ORDERING = "fcfs-ordering-policy"
DETECTOR = "concurrency-detector"


def enable_flow_control(values, max_concurrency, max_requests, request_ttl):
    if max_concurrency < 1 or max_requests < 1:
        raise ValueError("max_concurrency and max_requests must be at least 1")
    custom = values["router"]["epp"]["pluginsCustomConfig"]
    name = values["router"]["epp"]["pluginsConfigFile"]
    if name not in custom:
        raise ValueError(
            f"pluginsCustomConfig has no entry for pluginsConfigFile {name!r}"
        )
    config = yaml.safe_load(custom[name])
    if not isinstance(config, dict) or config.get("kind") != "EndpointPickerConfig":
        raise ValueError(f"{name} is not an EndpointPickerConfig")
    if "flowControl" in config or "flowControl" in config.get("featureGates", []):
        raise ValueError(f"{name} already configures flow control")
    plugin_types = {p["type"] for p in config.get("plugins", [])}
    for plugin_type in (FAIRNESS, ORDERING, DETECTOR):
        if plugin_type in plugin_types:
            raise ValueError(f"{name} already declares plugin {plugin_type}")
    config.setdefault("featureGates", []).append("flowControl")
    config.setdefault("plugins", []).extend(
        [
            {"type": FAIRNESS},
            {"type": ORDERING},
            {
                "type": DETECTOR,
                "parameters": {
                    # Per model server: pool dispatch capacity scales with
                    # ready vLLM replicas.
                    "maxConcurrency": max_concurrency,
                    "concurrencyMode": "requests",
                    "headroom": 0.0,
                },
            },
        ]
    )
    config["flowControl"] = {
        "maxRequests": str(max_requests),
        "defaultRequestTTL": request_ttl,
        "saturationDetector": {"pluginRef": DETECTOR},
        "priorityBands": [
            {
                "priority": 0,
                "maxRequests": str(max_requests),
                "fairnessPolicyRef": FAIRNESS,
                "orderingPolicyRef": ORDERING,
            }
        ],
    }
    custom[name] = yaml.safe_dump(config, sort_keys=False)
    return values


def main(argv):
    if len(argv) != 5:
        sys.exit(__doc__)
    path, max_concurrency, max_requests, request_ttl = (
        argv[1],
        int(argv[2]),
        int(argv[3]),
        argv[4],
    )
    with open(path, encoding="utf-8") as f:
        values = yaml.safe_load(f)
    enable_flow_control(values, max_concurrency, max_requests, request_ttl)
    with open(path, "w", encoding="utf-8") as f:
        yaml.safe_dump(values, f, sort_keys=False)


if __name__ == "__main__":
    main(sys.argv)
