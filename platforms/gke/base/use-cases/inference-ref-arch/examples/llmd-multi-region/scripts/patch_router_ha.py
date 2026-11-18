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
"""Applies HA hardening patches to a rendered llm-d-router-standalone manifest.

Sets priorityClassName and zonal topologySpreadConstraints on both the Envoy
proxy Deployment (<release>-proxy) and the EPP StatefulSet (<release>-epp), and
raises envoy-proxy's preStop sleep so in-flight streams drain past the cross-
region ALB health-check window. Fails fast if the expected HA workloads are
absent.

Usage: patch_router_ha.py <rendered.yaml> <release> <priority_class> <prestop_sec>
"""

import sys

import yaml


def _zone_spread(match_labels):
    return {
        "maxSkew": 1,
        "topologyKey": "topology.kubernetes.io/zone",
        "whenUnsatisfiable": "ScheduleAnyway",
        "labelSelector": {"matchLabels": dict(match_labels)},
    }


def patch_router_docs(docs, release, priority_class, prestop_sec):
    found_proxy = False
    found_epp = False
    proxy_name = f"{release}-proxy"
    epp_name = f"{release}-epp"

    for doc in docs:
        if not isinstance(doc, dict):
            continue
        kind = doc.get("kind")
        name = doc.get("metadata", {}).get("name")
        if kind == "Deployment" and name == proxy_name:
            found_proxy = True
            pod_spec = doc["spec"]["template"]["spec"]
            pod_spec["priorityClassName"] = priority_class
            pod_spec["topologySpreadConstraints"] = [
                _zone_spread(doc["spec"]["selector"]["matchLabels"])
            ]
            envoy_found = False
            for container in pod_spec.get("containers", []):
                if container.get("name") == "envoy-proxy":
                    envoy_found = True
                    container.setdefault("lifecycle", {})["preStop"] = {
                        "sleep": {"seconds": prestop_sec}
                    }
            if not envoy_found:
                raise ValueError(
                    f"Deployment/{proxy_name} has no 'envoy-proxy' container"
                )
        elif kind == "StatefulSet" and name == epp_name:
            found_epp = True
            pod_spec = doc["spec"]["template"]["spec"]
            pod_spec["priorityClassName"] = priority_class
            pod_spec["topologySpreadConstraints"] = [
                _zone_spread(doc["spec"]["selector"]["matchLabels"])
            ]

    if not found_proxy or not found_epp:
        raise ValueError(
            f"expected HA router Deployment/{proxy_name} (found={found_proxy}) "
            f"and StatefulSet/{epp_name} (found={found_epp}); check router.proxy.mode=service"
        )
    return docs


def main(argv):
    if len(argv) != 5:
        sys.exit(__doc__)
    path, release, priority_class, prestop_sec = (
        argv[1],
        argv[2],
        argv[3],
        int(argv[4]),
    )
    if prestop_sec < 0:
        sys.exit("prestop_sec must be >= 0")
    with open(path, encoding="utf-8") as f:
        docs = [d for d in yaml.safe_load_all(f) if d is not None]
    patch_router_docs(docs, release, priority_class, prestop_sec)
    with open(path, "w", encoding="utf-8") as f:
        yaml.safe_dump_all(docs, f, sort_keys=False)


if __name__ == "__main__":
    main(sys.argv)
