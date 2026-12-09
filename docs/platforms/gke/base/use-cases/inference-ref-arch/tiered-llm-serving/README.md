# Tiered LLM serving with TorchTPU v6e, GPU fallback, llm-d, and gVisor Agent Substrate on Google Kubernetes Engine (GKE)

This guide deploys a production-grade, two-tier LLM serving stack powered by
**GKE Inference Gateway**, **`llm-d` Endpoint Picker (EPP)**, **LeaderWorkerSet
(LWS)**, **GKE Pod Snapshots**, **Adaptive Model Router**, and a **gVisor Agent
Substrate Sandbox Fleet**, exposed through an **IAP-protected HTTPS Cloud
Endpoints URL** (`https://llm-router.<cluster>.endpoints.<project>.cloud.goog`).

This example is built on top of the
[GKE Inference reference architecture](/docs/platforms/gke/base/use-cases/inference-ref-arch/README.md).

## Architecture overview

| Tier                               | Model                         | Primary Hardware                                                                 | Fallback Hardware                                                                          | Routing Pool                              |
| ---------------------------------- | ----------------------------- | -------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------ | ----------------------------------------- |
| **Tier 1 (Deep Reasoning / Plan)** | `deepseek-ai/DeepSeek-V4-Pro` | Multi-host Cloud TPU v6e `2x4` LWS (`size: 2`, TP=8, PP=2, `tpu-v6e-2x4-strict`) | Multi-node 8× NVIDIA H100/A100 LWS (`size: 2`, TP=8, PP=2, `gpu-h100-80gb-high-x8-strict`) | `deepseek-tpu-pool` → `deepseek-gpu-pool` |
| **Tier 2 (Fast / Tool-Call)**      | `google/gemma-4-31b-it`       | Single-host Cloud TPU v6e `2x2` LWS (`size: 1`, TP=4, `tpu-v6e-2x2-strict`)      | Single-node 4× NVIDIA L4/A100 Deployment (`gpu-l4-24gb-x4-strict`)                         | `gemma4-tpu-pool` → `gemma4-gpu-pool`     |

```text
[Antigravity Surface: IDE / agy CLI / App]
                  │
                  ▼ (HTTPS + IAP: llm-router.<cluster>.endpoints.<project>.cloud.goog)
      ┌───────────────────────┐
      │ Adaptive Model Router │ ◄── [Rules / Optional Gemini Decisions API]
      └───────────┬───────────┘
                  │
         ┌────────┴──────────────────────────┐
         ▼                                   ▼
 [Fast / Tool-Call Tier]           [Deep Reasoning / Plan Tier]
   google/gemma-4-31b-it             deepseek-ai/DeepSeek-V4-Pro
   (TPU v6e-4 -> L4/A100 GPU)        (TPU v6e-16 LWS -> H100/A100 LWS)
         ▲                                   ▲
         └─────────────────┬─────────────────┘
                           │ Prefix-Cache Aware Hits (llm-d EPP v1.1.0)
                  ┌────────┴────────┐
                  │ GKE Inf Gateway │ (gke-l7-rilb internal VIP)
                  └────────┬────────┘
                           │
      ┌────────────────────┴─────────────────────┐
      │   Agent Substrate Sandbox Fleet (gVisor) │
      │  • Antigravity Actor (Pod Snapshots)     │
      │  • Local Git Worktree (Shared PVC)       │
      │  • Headless Chrome (127.0.0.1:9222)      │
      │  • GKE & Dev Docs MCP Clients            │
      └──────────────────────────────────────────┘
```

## Before you begin

- Deploy and configure the
  [GKE Inference reference implementation](/platforms/gke/base/use-cases/inference-ref-arch/terraform/README.md)
  first (either `deploy-ap.sh` for GKE Autopilot or `deploy-standard.sh` for GKE
  Standard). This provisions the VPC, GKE cluster (`ADVANCED_DATAPATH`), core
  model-agnostic Custom ComputeClasses (`tpu-v6e-2x4-strict`,
  `tpu-v6e-2x2-strict`, `gpu-h100-80gb-high-x8-strict`,
  `gpu-l4-24gb-x4-strict`), GMP auto-monitoring, LWS, and Inference Gateway
  CRDs.

- Enable GKE Pod Snapshots on the cluster (until cluster-level Pod Snapshots
  Terraform support is merged):

  ```shell
  gcloud beta container clusters update "${cluster_name}" \
    --enable-pod-snapshots \
    --location="${cluster_region}" \
    --project="${cluster_project_id}"
  ```

- Get access to both models by accepting their license terms on Hugging Face:

  - **Gemma 4 (Tier 2 — Fast / Tool-Call):**
    - [**google/gemma-4-31b-it**](https://huggingface.co/google/gemma-4-31b-it)
      (accept the Gemma Terms of Use)
  - **DeepSeek V4 Pro (Tier 1 — Deep Reasoning / Plan):**
    - [**deepseek-ai/DeepSeek-V4-Pro**](https://huggingface.co/deepseek-ai/DeepSeek-V4-Pro)
      (accept the DeepSeek Model License)

- Ensure your
  [Hugging Face Hub **Read** access token](/platforms/gke/base/core/huggingface/initialize/README.md)
  has been added to Secret Manager
  (`<prefix>-huggingface-hub-access-token-read`).

## Create and configure the Google Cloud resources (Terraform)

The use-case Terraform terraservice declaratively provisions:

- Regional internal static IP for GKE Inference Gateway (`gke-l7-rilb`).
- Dedicated GCS buckets for the TorchTPU Pallas compilation cache and GKE Pod
  Snapshots (`--soft-delete-duration=0` for vLLM and Agent Substrate).
- Direct Workload Identity Federation (`principal://`, zero GSA) IAM bindings
  for `llm-inference-sa` on the model weights bucket, Pallas cache bucket, vLLM
  snapshots bucket, and Hugging Face Secret Manager secret, plus GKE service
  agent IAM for the Pod Snapshot controller.
- Global external static IP, Cloud Endpoints DNS
  (`llm-router.<cluster>.endpoints.<project>.cloud.goog`), Google-managed SSL
  certificate, External HTTPS Gateway (`gke-l7-global-external-managed`), IAP
  `GCPBackendPolicy`, and `roles/iap.httpsResourceAccessor` for
  `domain:<iap_domain>`.
- All Kustomize manifests (tiered serving stack, Adaptive Model Router, External
  HTTPS Gateway, and gVisor Antigravity Actor Sandbox Fleet).

1. Source the shared environment configuration and apply the use-case Terraform:

   ```shell
   source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"

   export TF_PLUGIN_CACHE_DIR="${ACP_REPO_DIR}/.terraform.d/plugin-cache"
   export TF_VAR_iap_domain="${TF_VAR_iap_domain:-gcp.solutions}"

   cd "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback/terraform" && \
   rm -rf .terraform/ && \
   terraform init && \
   terraform plan -input=false -out=tfplan && \
   terraform apply -input=false tfplan && \
   rm tfplan
   ```

2. Record the Terraform outputs (`external_router_url`, `external_router_ip`,
   `internal_gateway_ip`).

## Download the models to Cloud Storage

Run the Hugging Face model download job for each tier so weights are cached in
your Cloud Storage bucket and mounted via GCS FUSE.

### Tier 2: Download `google/gemma-4-31b-it`

```shell
export HF_MODEL_ID="google/gemma-4-31b-it"
source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"

"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/configure_huggingface.sh"
kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/huggingface"

watch --color --interval 5 --no-title \
"kubectl --namespace=${huggingface_hub_downloader_kubernetes_namespace_name} get job/${HF_MODEL_ID_HASH}-hf-model-to-gcs | GREP_COLORS='mt=01;92' egrep --color=always -e '^' -e 'Complete'
echo '\nLogs (last 10 lines):'
kubectl --namespace=${huggingface_hub_downloader_kubernetes_namespace_name} logs job/${HF_MODEL_ID_HASH}-hf-model-to-gcs --all-containers --tail 10"
```

Once `Complete` (`1/1`), clean up the job:

```shell
kubectl delete --ignore-not-found --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/huggingface"
```

### Tier 1: Download `deepseek-ai/DeepSeek-V4-Pro`

```shell
export HF_MODEL_ID="deepseek-ai/DeepSeek-V4-Pro"
source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"

"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/configure_huggingface.sh"
kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/huggingface"

watch --color --interval 5 --no-title \
"kubectl --namespace=${huggingface_hub_downloader_kubernetes_namespace_name} get job/${HF_MODEL_ID_HASH}-hf-model-to-gcs | GREP_COLORS='mt=01;92' egrep --color=always -e '^' -e 'Complete'
echo '\nLogs (last 10 lines):'
kubectl --namespace=${huggingface_hub_downloader_kubernetes_namespace_name} logs job/${HF_MODEL_ID_HASH}-hf-model-to-gcs --all-containers --tail 10"
```

Once `Complete` (`1/1`), clean up the job:

```shell
kubectl delete --ignore-not-found --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/huggingface"
```

## Container images

This use case uses verified upstream container images out of the box (no custom
image build is required):

| Component                         | Image                                                       |
| --------------------------------- | ----------------------------------------------------------- |
| **TorchTPU vLLM (TPU v6e)**       | `docker.io/vllm/vllm-torchtpu:v0.34.0`                      |
| **CUDA vLLM (GPU fallback)**      | `docker.io/vllm/vllm-openai:v0.35.0`                        |
| **`llm-d` Endpoint Picker (EPP)** | `ghcr.io/llm-d/llm-d-router-endpoint-picker:v1.1.0`         |
| **Adaptive Model Router & Actor** | `python:3.12-slim` (code mounted via Kustomize `ConfigMap`) |
| **Headless Chrome Sidecar**       | `chromedp/headless-shell:stable`                            |

> [!TIP] For private or air-gapped clusters, mirror these images into your
> project's Artifact Registry repository and override the image references via
> Kustomize `images:` transformers.

## Deploy the Kubernetes manifests via Kustomize

If you applied the Terraform terraservice above, all Kubernetes manifests are
already deployed. To configure or re-apply individual Kustomize components
directly:

```shell
source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"

# Generate base/deployment.env from shared config
"${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/tiered-llm-serving/configure_deployment.sh"

# Apply Adaptive Model Router and External IAP Gateway
kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/tiered-llm-serving/adaptive-model-router"
kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/tiered-llm-serving/external-gateway"

# Apply Tiered Serving Stack (DeepSeek-V4-Pro + Gemma 4 + Gateway/EPP + Pod Snapshots + GMP)
kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback"

# Apply Agent Substrate gVisor Sandbox Fleet & Zero-Trust NetworkPolicy
kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation"
```

Watch the control plane and workloads until ready:

```shell
kubectl get gateway,inferencepool,httproute,gcpbackendpolicy,podmonitoring,podsnapshotpolicy,lws,deploy,pods -n llm-inference
kubectl get pods,pvc,networkpolicy,podsnapshotpolicy -n agent-substrate
```

## Test the deployment

### 1. Verify IAP-protected public endpoint & TLS certificate

Wait for the Google-managed SSL certificate to reach `ACTIVE`:

```shell
gcloud compute ssl-certificates describe "${cluster_name}-router-cert" \
  --global \
  --project="${cluster_project_id}" \
  --format="value(managed.status,managed.domainStatus)"
```

Verify unauthenticated requests are intercepted by IAP (returns `302` redirect
to Google Sign-In or `401`):

```shell
export ROUTER_URL="https://llm-router.${cluster_name}.endpoints.${cluster_project_id}.cloud.goog"
curl -sI "${ROUTER_URL}/v1/models"
```

### 2. Verify Adaptive Model Router tiering & GPU fallback (in-cluster)

From inside the gVisor `antigravity-actor` sandbox pod:

```shell
ACTOR_POD="$(kubectl get pod -n agent-substrate -l app.kubernetes.io/name=antigravity-actor -o jsonpath='{.items[0].metadata.name}')"

# Verify Adaptive Model Router /v1/models endpoint
kubectl exec -n agent-substrate "${ACTOR_POD}" -c antigravity-actor -- \
  python3 -c 'import urllib.request; print(urllib.request.urlopen("http://adaptive-model-router.llm-inference.svc.cluster.local:8080/v1/models", timeout=5).read().decode())'

# Verify Fast / Tool-Call Tier (routes to google/gemma-4-31b-it)
kubectl exec -n agent-substrate "${ACTOR_POD}" -c antigravity-actor -- \
  python3 -c '
import json, urllib.request
req = urllib.request.Request(
    "http://adaptive-model-router.llm-inference.svc.cluster.local:8080/v1/chat/completions",
    data=json.dumps({"model": "auto", "messages": [{"role": "user", "content": "Say hello"}]}).encode(),
    headers={"Content-Type": "application/json", "X-Model-Tier": "fast"},
)
with urllib.request.urlopen(req, timeout=60) as r:
    print(r.headers.get("X-Routed-Model"), r.read().decode())
'

# Verify Deep Reasoning Tier (routes to deepseek-ai/DeepSeek-V4-Pro)
kubectl exec -n agent-substrate "${ACTOR_POD}" -c antigravity-actor -- \
  python3 -c '
import json, urllib.request
req = urllib.request.Request(
    "http://adaptive-model-router.llm-inference.svc.cluster.local:8080/v1/chat/completions",
    data=json.dumps({"model": "auto", "messages": [{"role": "user", "content": "Design a multi-region failover architecture step by step"}]}).encode(),
    headers={"Content-Type": "application/json"},
)
with urllib.request.urlopen(req, timeout=60) as r:
    print(r.headers.get("X-Routed-Model"), r.read().decode())
'
```

### 3. Verify zero-trust isolation from the gVisor sandbox

Confirm the GCP Metadata Server (`169.254.169.254`) is blocked by Dataplane V2
`NetworkPolicy`:

```shell
kubectl exec -n agent-substrate "${ACTOR_POD}" -c antigravity-actor -- \
  python3 -c '
import urllib.request
try:
    urllib.request.urlopen("http://169.254.169.254/computeMetadata/v1/", timeout=3)
    print("FAIL: metadata server reachable")
except Exception as e:
    print("PASS: metadata server blocked:", e)
'
```

### 4. Verify observability metrics in Cloud Monitoring (GMP)

Query the following PromQL metrics in Cloud Monitoring Metrics Explorer:

- **vLLM TTFT (P95):**
  `histogram_quantile(0.95, sum(rate(vllm:time_to_first_token_seconds_bucket[5m])) by (le, llm_model, llm_accelerator))`
- **vLLM Token Throughput:**
  `sum(rate(vllm:generation_tokens_total[1m])) by (llm_model, llm_accelerator)`
- **Adaptive Router Decisions:**
  `sum(rate(adaptive_router_requests_total[5m])) by (tier, model, reason)`
- **Running Agents:**
  `count(kube_pod_status_phase{namespace="agent-substrate", phase="Running"})`

## Clean up (Teardown everything)

1. Destroy the use-case Terraform resources (External Gateway, IAP binding,
   Cloud Endpoints DNS, SSL cert, Adaptive Model Router, Antigravity Actor
   Fleet, tiered serving stack, internal static IP, and GCS buckets):

   ```shell
   source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"

   cd "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback/terraform" && \
   terraform destroy -input=false -auto-approve
   ```

2. Teardown the underlying GKE Inference reference architecture:

   **GKE Autopilot**

   ```shell
   "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/teardown-ap.sh"
   ```

   **GKE Standard**

   ```shell
   "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/teardown-standard.sh"
   ```
