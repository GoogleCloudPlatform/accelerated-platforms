# Tiered LLM serving with TorchTPU v6e, GPU fallback, llm-d, and gVisor Agent Substrate on Google Kubernetes Engine (GKE)

This guide deploys a two-role LLM serving stack powered by **GKE Inference
Gateway**, **`llm-d` Endpoint Picker (EPP)**, **LeaderWorkerSet (LWS)**, **GKE
Pod Snapshots** (on the single-node fast GPU fallback), a streaming **Adaptive
Model Router** with TPU-to-GPU failover and circuit breaking, and a
single-replica **gVisor Agent Substrate placeholder actor**, exposed through an
**IAP-protected HTTPS Cloud Endpoints URL**
(`https://llm-router.<cluster>.endpoints.<project>.cloud.goog`).

This example is built on top of the
[GKE Inference reference architecture](/docs/platforms/gke/base/use-cases/inference-ref-arch/README.md).

## Architecture overview

| Model Role          | Variable          | Default Model                 | Primary Hardware                                                                                                    | Fallback Hardware                                                                                                          | Routing Pool                                |
| ------------------- | ----------------- | ----------------------------- | ------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------- |
| **Reasoning model** | `REASONING_MODEL` | `deepseek-ai/DeepSeek-V4-Pro` | Multi-host Cloud TPU v6e `8x8` LWS (`size: 16`, DP=16, TP=4, EP=64, `tpu-v6e-8x8-strict`)                           | Multi-node 8× NVIDIA H100 80GB LWS (`size: 2`, TP=8, PP=2, `gpu-h100-80gb-high-x8`)                                        | `reasoning-tpu-pool` → `reasoning-gpu-pool` |
| **Fast model**      | `FAST_MODEL`      | `google/gemma-4-31b-it`       | Single-host Cloud TPU v6e `2x2` LWS (`replicas: 2`, `size: 1`, TP=4, `tpu-v6e-2x2-strict`, `--max-model-len=16384`) | Single-node 1× NVIDIA RTX PRO 6000 96GB Deployment (TP=1, `bfloat16`, `gpu-rtx-pro-6000-96gb-x1`, `--max-model-len=16384`) | `fast-tpu-pool` → `fast-gpu-pool`           |

Both fast-tier pools enforce `--max-model-len=16384` so prompts behave
identically across the TPU primary and the RTX PRO 6000 GPU fallback.

### Failover and streaming behavior

- **Primary traffic (100% TPU):** The primary `HTTPRoute` rule sends 100% of
  traffic to the TPU `InferencePool`.
- **Router-driven GPU failover:** When the TPU upstream returns HTTP `502`,
  `503`, `504`, or fails to connect before any response bytes are sent,
  `adaptive-model-router` retries once with `X-Accelerator-Override: gpu`
  (matching both `/v1/chat/completions` and `/v1/completions`).
- **Per-tier circuit breaker:** After 3 consecutive TPU failures on a tier, the
  router opens that tier's circuit breaker and routes requests directly to GPU
  for a 30-second cool-down before probing TPU again. Every response includes
  `X-Served-Accelerator` (`tpu` or `gpu`) and `X-Fallback-Used` (`true` or
  `false`), and `/metrics` exposes `adaptive_router_fallbacks_total` and
  `adaptive_router_circuit_breaker_open`.
- **Incremental streaming:** `adaptive-model-router` streams upstream chunks
  directly to the client (`stream: true`) with a 3600-second upstream timeout
  matching the `GCPBackendPolicy`.
- **Direct Gateway path:** The placeholder agent actor also allows egress to the
  internal Gateway VIP (`INTERNAL_GATEWAY_IP`) for direct testing; requests sent
  directly to the Gateway bypass `adaptive-model-router` and do not receive
  automatic TPU-to-GPU failover.

### Supported configurable models

Select any model per role via `TF_VAR_reasoning_model` and `TF_VAR_fast_model`:

- **`REASONING_MODEL` (Reasoning model):** `deepseek-ai/DeepSeek-V4-Pro`
  (default), `moonshotai/Kimi-K3.1-Pro`, `Qwen/Qwen4-Max`, `zai-org/GLM-5.4`,
  `mistralai/Mistral-Large-4`.
- **`FAST_MODEL` (Fast model):** `google/gemma-4-31b-it` (default),
  `Qwen/Qwen4-35B`, `mistralai/Mistral-Small-4`.

```mermaid
flowchart TD
    Surface["Antigravity Surface (IDE / agy CLI / App)"]
    ExtGW["External HTTPS Gateway + IAP (gke-l7-global-external-managed)"]
    Router["Adaptive Model Router (Streaming + TPU->GPU Failover + Circuit Breaker)"]
    InfGW["GKE Inference Gateway (gke-l7-rilb Internal VIP)"]
    EPP["llm-d Endpoint Pickers (2x HA v1.1.0 Prefix-Cache & KV-Cache Aware)"]
    FastTPU["Fast Model Primary: FAST_MODEL on 2x TPU v6e-4 LWS (TorchTPU, max-len 16384)"]
    FastGPU["Fast Model Fallback: FAST_MODEL on 1x RTX PRO 6000 96GB (Pod Snapshots, max-len 16384)"]
    ReasoningTPU["Reasoning Model Primary: REASONING_MODEL on TPU v6e-64 LWS (TorchTPU, 8x8)"]
    ReasoningGPU["Reasoning Model Fallback: REASONING_MODEL on 2x8 H100 80GB LWS"]
    Agents["Placeholder Agent Actor (1x gVisor + NetworkPolicy + Headless Chrome)"]

    Surface -->|"HTTPS + IAP"| ExtGW
    ExtGW --> Router
    Agents -->|"Zero-Trust NetworkPolicy (Failover)"| Router
    Agents -.->|"Direct VIP (No Failover)"| InfGW
    Router -->|"X-Model-Tier + X-Model-Id"| InfGW
    InfGW <-->|"ext-proc :9002"| EPP
    InfGW -->|"100% Primary"| FastTPU
    InfGW -.->|"X-Accelerator-Override: gpu"| FastGPU
    InfGW -->|"100% Primary"| ReasoningTPU
    InfGW -.->|"X-Accelerator-Override: gpu"| ReasoningGPU
```

## Before you begin

- **Quota and cost prerequisites:** With the default replica counts enabled, the
  serving stack requests **72 Cloud TPU v6e chips** (1× `8x8` slice of 64 chips
  for the reasoning model + 2× `2x2` slices of 4 chips for the fast model) and
  **16 NVIDIA H100 80GB GPUs + 1 NVIDIA RTX PRO 6000 96GB GPU** (2×8 LWS for
  reasoning GPU fallback + 1×1 Deployment for fast GPU fallback) in your cluster
  region. Verify regional quota and budget before applying all pools
  simultaneously, or scale down unused pools after deployment.

- **Single-node GPU Pod Snapshots prerequisite:** Cooperative Pod Snapshots are
  configured only on the single-node `fast-gpu-fallback` Deployment (multi-node
  LWS snapshots on `reasoning-gpu-fallback` are not enabled). Before relying on
  GPU Pod Snapshots, apply the node-setup DaemonSet from
  [vllm-podsnapshot-fast-restore/node-setup](/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-podsnapshot-fast-restore/node-setup).

- Deploy and configure the
  [GKE Inference reference implementation](/platforms/gke/base/use-cases/inference-ref-arch/terraform/README.md)
  first (either `deploy-ap.sh` for GKE Autopilot or `deploy-standard.sh` for GKE
  Standard). This provisions the VPC, GKE cluster (`ADVANCED_DATAPATH`), core
  model-agnostic Custom ComputeClasses (`tpu-v6e-8x8-strict` and
  `tpu-v6e-2x2-strict` for the TPU pools, `gpu-h100-80gb-high-x8` and
  `gpu-rtx-pro-6000-96gb-x1` for the GPU fallback pools), GMP auto-monitoring,
  LWS, and Inference Gateway CRDs.

- Enable **GKE Pod Snapshots** before running `deploy-ap.sh` or
  `deploy-standard.sh`.

  ```shell
  export TF_VAR_cluster_addons_pod_snapshots_enabled="true"
  ```

- Accept the license terms on Hugging Face for your chosen `REASONING_MODEL` and
  `FAST_MODEL` (defaults:
  [**deepseek-ai/DeepSeek-V4-Pro**](https://huggingface.co/deepseek-ai/DeepSeek-V4-Pro)
  and
  [**google/gemma-4-31b-it**](https://huggingface.co/google/gemma-4-31b-it)).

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
  for `llm-inference-sa` (`roles/storage.objectViewer` on the read-only model
  weights bucket, `roles/storage.objectUser` on the Pallas cache and vLLM
  snapshots buckets, and `roles/secretmanager.secretAccessor` on the Hugging
  Face Secret Manager secret), plus GKE service agent IAM for the Pod Snapshot
  controller.
- Global external static IP, Cloud Endpoints DNS
  (`llm-router.<cluster>.endpoints.<project>.cloud.goog`), Google-managed SSL
  certificate, and host-scoped `roles/iap.httpsResourceAccessor`
  (`request.host == "<external_endpoint>"`) for `domain:<iap_domain>`.
- Cloud Monitoring dashboard (vLLM latency/throughput, KV-cache, Adaptive Model
  Router decisions, TPU vs GPU traffic split, EPP readiness/latency, NVIDIA
  DCGM, Cloud TPU duty cycle, and placeholder gVisor actor pods) and alert
  policies (TPU circuit breaker open, high GPU fallback rate, high vLLM waiting
  queue).

- Source the shared environment configuration.

  ```shell
  source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"
  ```

- Set the Terraform plugin cache directory.

  ```shell
  export TF_PLUGIN_CACHE_DIR="${ACP_REPO_DIR}/.terraform.d/plugin-cache"
  ```

- (Optional) Override the default `REASONING_MODEL` and `FAST_MODEL` before
  running Terraform.

  ```shell
  export TF_VAR_reasoning_model="deepseek-ai/DeepSeek-V4-Pro"
  ```

  ```shell
  export TF_VAR_fast_model="google/gemma-4-31b-it"
  ```

- Set the IAP domain.

  ```shell
  export TF_VAR_iap_domain="<YOUR_DOMAIN>"
  ```

- Apply the use-case Terraform terraservice.

  ```shell
  cd "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback/terraform" && rm -rf .terraform/ && terraform init && terraform plan -input=false -out=tfplan && terraform apply -input=false tfplan && rm tfplan
  ```

- Record the Terraform outputs (`external_router_url`, `external_router_ip`,
  `internal_gateway_ip`).

## Download the models to Cloud Storage

Run the Hugging Face model download job for each tier so weights are cached in
your Cloud Storage bucket and mounted via GCS FUSE.

### Download `FAST_MODEL`

- Set the model ID from Terraform output.

  ```shell
  export HF_MODEL_ID="$(terraform -chdir="${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback/terraform" output -raw fast_model)"
  ```

- Source the environment configuration.

  ```shell
  source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"
  ```

- Configure the model download job.

  ```shell
  "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/configure_huggingface.sh"
  ```

- Deploy the model download job.

  ```shell
  kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/huggingface"
  ```

- Watch the model download job until `Complete` (`1/1`).

  ```shell
  watch --color --interval 5 --no-title "kubectl --namespace=${huggingface_hub_downloader_kubernetes_namespace_name} get job/${HF_MODEL_ID_HASH}-hf-model-to-gcs | GREP_COLORS='mt=01;92' egrep --color=always -e '^' -e 'Complete'"
  ```

- Delete the model download job.

  ```shell
  kubectl delete --ignore-not-found --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/huggingface"
  ```

### Download `REASONING_MODEL`

- Set the model ID from Terraform output.

  ```shell
  export HF_MODEL_ID="$(terraform -chdir="${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback/terraform" output -raw reasoning_model)"
  ```

- Source the environment configuration.

  ```shell
  source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"
  ```

- Configure the model download job.

  ```shell
  "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/configure_huggingface.sh"
  ```

- Deploy the model download job.

  ```shell
  kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/huggingface"
  ```

- Watch the model download job until `Complete` (`1/1`).

  ```shell
  watch --color --interval 5 --no-title "kubectl --namespace=${huggingface_hub_downloader_kubernetes_namespace_name} get job/${HF_MODEL_ID_HASH}-hf-model-to-gcs | GREP_COLORS='mt=01;92' egrep --color=always -e '^' -e 'Complete'"
  ```

- Delete the model download job.

  ```shell
  kubectl delete --ignore-not-found --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/huggingface"
  ```

## Deploy the Kubernetes manifests via Kustomize

Export the deployment variables from Terraform outputs, generate the Kustomize
`.env` and secret config files with `configure_deployment.sh`, and deploy all
pre-rendered Kubernetes manifests with Kustomize:

- Source the environment configuration.

  ```shell
  source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"
  ```

- Set the Terraform directory.

  ```shell
  export TF_DIR="${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback/terraform"
  ```

- Export all deployment variables from Terraform outputs.

  ```shell
  export INFERENCE_KUBERNETES_NAMESPACE="$(terraform -chdir="${TF_DIR}" output -raw inference_namespace)"
  ```

  ```shell
  export INFERENCE_KUBERNETES_SERVICE_ACCOUNT="$(terraform -chdir="${TF_DIR}" output -raw inference_service_account)"
  ```

  ```shell
  export AGENT_SUBSTRATE_NAMESPACE="$(terraform -chdir="${TF_DIR}" output -raw agent_substrate_namespace)"
  ```

  ```shell
  export REASONING_MODEL="$(terraform -chdir="${TF_DIR}" output -raw reasoning_model)"
  ```

  ```shell
  export FAST_MODEL="$(terraform -chdir="${TF_DIR}" output -raw fast_model)"
  ```

  ```shell
  export GEMINI_DECISIONS_API_URL="$(terraform -chdir="${TF_DIR}" output -raw gemini_decisions_api_url)"
  ```

  ```shell
  export INTERNAL_GATEWAY_IP="$(terraform -chdir="${TF_DIR}" output -raw internal_gateway_ip)"
  ```

  ```shell
  export INFERENCE_GATEWAY_URL="http://${INTERNAL_GATEWAY_IP}"
  ```

  ```shell
  export PROXY_SUBNET_CIDR="$(terraform -chdir="${TF_DIR}" output -raw proxy_subnet_cidr)"
  ```

  ```shell
  export EXTERNAL_GATEWAY_ADDRESS_NAME="$(terraform -chdir="${TF_DIR}" output -raw external_gateway_address_name)"
  ```

  ```shell
  export EXTERNAL_GATEWAY_SSL_CERT_NAME="$(terraform -chdir="${TF_DIR}" output -raw external_gateway_ssl_cert_name)"
  ```

  ```shell
  export EXTERNAL_GATEWAY_HOSTNAME="$(terraform -chdir="${TF_DIR}" output -raw external_gateway_hostname)"
  ```

  ```shell
  export PALLAS_CACHE_BUCKET_NAME="$(terraform -chdir="${TF_DIR}" output -raw pallas_cache_bucket_name)"
  ```

  ```shell
  export VLLM_SNAPSHOTS_BUCKET_NAME="$(terraform -chdir="${TF_DIR}" output -raw vllm_snapshots_bucket_name)"
  ```

  ```shell
  export AGENT_SNAPSHOTS_BUCKET="$(terraform -chdir="${TF_DIR}" output -raw agent_snapshots_bucket_name)"
  ```

- Generate the Kustomize configuration files from templates.

  ```shell
  "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/tiered-llm-serving/configure_deployment.sh"
  ```

- Apply the Tiered Serving Stack (`REASONING_MODEL` + `FAST_MODEL` +
  Gateway/EPP + Pod Snapshots + GMP).

  ```shell
  kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback"
  ```

- Apply the Adaptive Model Router.

  ```shell
  kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/tiered-llm-serving/adaptive-model-router"
  ```

- Apply the External IAP HTTPS Gateway.

  ```shell
  kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/tiered-llm-serving/external-gateway"
  ```

- Apply the placeholder gVisor agent actor (`antigravity-actor`, 1 replica,
  `sleep infinity`, does not trigger a Pod Snapshot checkpoint) and Zero-Trust
  `NetworkPolicy`.

  ```shell
  kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation"
  ```

- Check the inference namespace resources.

  ```shell
  kubectl get gateway,inferencepool,httproute,gcpbackendpolicy,podmonitoring,podsnapshotpolicy,pdb,networkpolicy,lws,deploy,pods -n "${INFERENCE_KUBERNETES_NAMESPACE}"
  ```

- Check the agent namespace resources.

  ```shell
  kubectl get pods,pvc,networkpolicy,podsnapshotpolicy -n "${AGENT_SUBSTRATE_NAMESPACE}"
  ```

## Test the deployment

### 1. Verify IAP-protected public endpoint & TLS certificate

Wait until the Google-managed TLS certificate provisioned by Terraform is up and
running (`ACTIVE`, typically 10–15 minutes after DNS propagation).

- Get the public router URL from Terraform outputs.

  ```shell
  export ROUTER_URL="$(terraform -chdir="${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback/terraform" output -raw external_router_url)"
  ```

- Verify unauthenticated requests are intercepted by IAP (`302` redirect or
  `401`).

  ```shell
  curl -sI "${ROUTER_URL}/v1/models"
  ```

- **Programmatic access through IAP (non-browser IDEs and CLIs):** For
  non-browser clients such as an IDE or CLI, authenticate by sending an IAP OIDC
  ID token whose audience is the OAuth 2.0 Client ID bound to your IAP-enabled
  backend service in the `Proxy-Authorization: Bearer <IAP_ID_TOKEN>` header
  (keeping `Authorization: Bearer <API_KEY>` free for OpenAI SDK clients). See
  the
  [IAP programmatic authentication documentation](https://cloud.google.com/iap/docs/authentication-howto)
  for minting OIDC tokens from a service account or workforce identity.

  ```shell
  curl -sS -H "Proxy-Authorization: Bearer ${IAP_ID_TOKEN}" "${ROUTER_URL}/v1/models"
  ```

### 2. Verify Adaptive Model Router tiering & GPU fallback (in-cluster)

- Get the placeholder `antigravity-actor` pod name.

  ```shell
  export ACTOR_POD="$(kubectl get pod -n "${AGENT_SUBSTRATE_NAMESPACE}" -l app.kubernetes.io/name=antigravity-actor -o jsonpath='{.items[0].metadata.name}')"
  ```

- Verify the Adaptive Model Router `/v1/models` endpoint.

  ```shell
  kubectl exec -n "${AGENT_SUBSTRATE_NAMESPACE}" "${ACTOR_POD}" -c antigravity-actor -- python3 -c 'import os, urllib.request; print(urllib.request.urlopen(os.environ["OPENAI_BASE_URL"] + "/models", timeout=5).read().decode())'
  ```

- Verify Fast model routing (`FAST_MODEL`).

  ```shell
  kubectl exec -n "${AGENT_SUBSTRATE_NAMESPACE}" "${ACTOR_POD}" -c antigravity-actor -- python3 -c 'import json, os, urllib.request; req = urllib.request.Request(os.environ["OPENAI_BASE_URL"] + "/chat/completions", data=json.dumps({"model": "auto", "messages": [{"role": "user", "content": "Say hello"}]}).encode(), headers={"Content-Type": "application/json", "X-Model-Tier": "fast"}); r = urllib.request.urlopen(req, timeout=60); print(r.headers.get("X-Routed-Model"), r.headers.get("X-Served-Accelerator"), r.read().decode())'
  ```

- Verify explicit GPU fallback routing (`X-Accelerator-Override: gpu`) and
  confirm `X-Served-Accelerator: gpu`.

  ```shell
  kubectl exec -n "${AGENT_SUBSTRATE_NAMESPACE}" "${ACTOR_POD}" -c antigravity-actor -- python3 -c 'import json, os, urllib.request; req = urllib.request.Request(os.environ["OPENAI_BASE_URL"] + "/chat/completions", data=json.dumps({"model": "auto", "messages": [{"role": "user", "content": "Say hello from GPU fallback"}]}).encode(), headers={"Content-Type": "application/json", "X-Model-Tier": "fast", "X-Accelerator-Override": "gpu"}); r = urllib.request.urlopen(req, timeout=60); print(r.headers.get("X-Routed-Model"), r.headers.get("X-Served-Accelerator"), r.read().decode())'
  ```

- Verify Reasoning model routing (`REASONING_MODEL`).

  ```shell
  kubectl exec -n "${AGENT_SUBSTRATE_NAMESPACE}" "${ACTOR_POD}" -c antigravity-actor -- python3 -c 'import json, os, urllib.request; req = urllib.request.Request(os.environ["OPENAI_BASE_URL"] + "/chat/completions", data=json.dumps({"model": "auto", "messages": [{"role": "user", "content": "Design a multi-region failover architecture step by step"}]}).encode(), headers={"Content-Type": "application/json"}); r = urllib.request.urlopen(req, timeout=60); print(r.headers.get("X-Routed-Model"), r.headers.get("X-Served-Accelerator"), r.read().decode())'
  ```

### 3. Verify zero-trust isolation from the gVisor sandbox

- Confirm the GCP Metadata Server (`169.254.169.254`) is blocked by the
  Kubernetes `NetworkPolicy`.

  ```shell
  kubectl exec -n "${AGENT_SUBSTRATE_NAMESPACE}" "${ACTOR_POD}" -c antigravity-actor -- python3 -c 'import urllib.request; urllib.request.urlopen("http://169.254.169.254/computeMetadata/v1/", timeout=3)'
  ```

### 4. Open the Cloud Monitoring dashboard

Terraform provisions the **Tiered LLM Serving & Agent Substrate** Cloud
Monitoring dashboard (vLLM TTFT/TPOT/token throughput/KV-cache, Adaptive Model
Router decisions, TPU vs GPU traffic split and fallbacks, EPP ready pods and
scheduling latency, NVIDIA DCGM GPU utilization, Cloud TPU duty cycle, and
running placeholder gVisor actor pods) plus alert policies for open TPU circuit
breakers, high GPU fallback rate, and high vLLM waiting queues.

- Get the Cloud Monitoring dashboard URL from Terraform outputs.

  ```shell
  terraform -chdir="${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback/terraform" output -raw monitoring_dashboard_url
  ```

## Clean up (Teardown everything)

Delete the Kubernetes resources first so the GKE Gateways release the reserved
internal/external static IPs and Google-managed SSL certificate before running
`terraform destroy`.

- Delete the placeholder agent actor and Zero-Trust `NetworkPolicy`.

  ```shell
  kubectl delete --ignore-not-found --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation"
  ```

- Delete the External IAP HTTPS Gateway.

  ```shell
  kubectl delete --ignore-not-found --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/tiered-llm-serving/external-gateway"
  ```

- Delete the Adaptive Model Router.

  ```shell
  kubectl delete --ignore-not-found --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/tiered-llm-serving/adaptive-model-router"
  ```

- Delete the Tiered Serving Stack.

  ```shell
  kubectl delete --ignore-not-found --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback"
  ```

- Source the shared environment configuration.

  ```shell
  source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"
  ```

- Destroy the use-case Terraform resources.

  ```shell
  cd "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback/terraform" && terraform destroy -input=false -auto-approve
  ```

- Teardown the underlying GKE Inference reference architecture (Autopilot).

  ```shell
  "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/teardown-ap.sh"
  ```

- Teardown the underlying GKE Inference reference architecture (Standard).

  ```shell
  "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/teardown-standard.sh"
  ```
