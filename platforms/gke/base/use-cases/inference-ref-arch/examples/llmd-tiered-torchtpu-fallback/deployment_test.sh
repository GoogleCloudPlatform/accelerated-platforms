#!/usr/bin/env bash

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
set -o errexit
set -o nounset
set -o pipefail

INFERENCE_NAMESPACE="${INFERENCE_KUBERNETES_NAMESPACE:-llm-inference}"
AGENT_NAMESPACE="${AGENT_SUBSTRATE_NAMESPACE:-agent-substrate}"
ROUTER_URL="http://adaptive-model-router.${INFERENCE_NAMESPACE}.svc.cluster.local:8080"

echo "Checking Adaptive Model Router rollout in namespace ${INFERENCE_NAMESPACE}..."
kubectl rollout status deployment/adaptive-model-router -n "${INFERENCE_NAMESPACE}" --timeout=300s

echo "Checking placeholder agent actor rollout in namespace ${AGENT_NAMESPACE}..."
kubectl rollout status deployment/antigravity-actor -n "${AGENT_NAMESPACE}" --timeout=300s

echo "Verifying /healthz and /v1/models from antigravity-actor..."
kubectl exec -n "${AGENT_NAMESPACE}" deploy/antigravity-actor -c antigravity-actor -- \
  python3 -c "import urllib.request; print(urllib.request.urlopen('${ROUTER_URL}/v1/models', timeout=10).read().decode())"

echo "Verifying GCP metadata server egress is blocked from antigravity-actor..."
if kubectl exec -n "${AGENT_NAMESPACE}" deploy/antigravity-actor -c antigravity-actor -- \
  python3 -c "import urllib.request; urllib.request.urlopen('http://169.254.169.254/computeMetadata/v1/', timeout=3)"; then
  echo "ERROR: Metadata server should not be reachable from antigravity-actor!"
  exit 1
fi
echo "Confirmed: GCP metadata server is unreachable."

echo "Verifying GPU fallback path (X-Accelerator-Override: gpu)..."
kubectl exec -n "${AGENT_NAMESPACE}" deploy/antigravity-actor -c antigravity-actor -- \
  python3 -c "
import json, urllib.request
req = urllib.request.Request(
    '${ROUTER_URL}/v1/chat/completions',
    data=json.dumps({
        'model': 'auto',
        'messages': [{'role': 'user', 'content': 'Reply with OK'}],
        'max_tokens': 8,
    }).encode(),
    headers={
        'Content-Type': 'application/json',
        'X-Model-Tier': 'fast',
        'X-Accelerator-Override': 'gpu',
    },
    method='POST',
)
with urllib.request.urlopen(req, timeout=60) as resp:
    assert resp.status == 200, f'Unexpected status: {resp.status}'
    assert resp.headers.get('X-Served-Accelerator') == 'gpu', resp.headers
    print('GPU fallback test succeeded:', resp.headers.get('X-Routed-Model'))
"
