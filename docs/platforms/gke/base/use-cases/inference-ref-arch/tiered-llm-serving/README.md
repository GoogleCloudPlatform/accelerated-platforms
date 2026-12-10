# Tiered LLM serving with TorchTPU v6e, GPU fallback, llm-d, and gVisor Agent Substrate on Google Kubernetes Engine (GKE)

This guide deploys a production-grade, two-tier LLM serving stack powered by
**GKE Inference Gateway**, **`llm-d` Endpoint Picker (EPP)**, **LeaderWorkerSet
(LWS)**, **GKE Pod Snapshots**, **Adaptive Model Router**, and a **gVisor Agent
Substrate Sandbox Fleet**, exposed through an **IAP-protected HTTPS Cloud
Endpoints URL** (`https://llm-router.<cluster>.endpoints.<project>.cloud.goog`).

This example is built on top of the
[GKE Inference reference architecture](/docs/platforms/gke/base/use-cases/inference-ref-arch/README.md).

## Architecture overview

| Tier                               | Variable          | Default Model                 | Primary Hardware                                                                 | Fallback Hardware                                                                          | Routing Pool                                |
| ---------------------------------- | ----------------- | ----------------------------- | -------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------ | ------------------------------------------- |
| **Tier 1 (Deep Reasoning / Plan)** | `REASONING_MODEL` | `deepseek-ai/DeepSeek-V4-Pro` | Multi-host Cloud TPU v6e `2x4` LWS (`size: 2`, TP=8, PP=2, `tpu-v6e-2x4-strict`) | Multi-node 8× NVIDIA H100/A100 LWS (`size: 2`, TP=8, PP=2, `gpu-h100-80gb-high-x8-strict`) | `reasoning-tpu-pool` → `reasoning-gpu-pool` |
| **Tier 2 (Fast / Tool-Call)**      | `FAST_MODEL`      | `google/gemma-4-31b-it`       | Single-host Cloud TPU v6e `2x2` LWS (`size: 1`, TP=4, `tpu-v6e-2x2-strict`)      | Single-node 4× NVIDIA L4/A100 Deployment (`gpu-l4-24gb-x4-strict`)                         | `fast-tpu-pool` → `fast-gpu-pool`           |

### Supported configurable models

Select any model per tier via `TF_VAR_reasoning_model` and `TF_VAR_fast_model`:

- **`REASONING_MODEL` (Tier 1):** `deepseek-ai/DeepSeek-V4-Pro` (default),
  `moonshotai/Kimi-K3.1-Pro`, `Qwen/Qwen4-Max`, `zai-org/GLM-5.4`,
  `mistralai/Mistral-Large-4`.
- **`FAST_MODEL` (Tier 2):** `google/gemma-4-31b-it` (default),
  `Qwen/Qwen4-35B`, `mistralai/Mistral-Small-4`.

```mermaid
flowchart TD
    Surface["Antigravity Surface (IDE / agy CLI / App)"]
    ExtGW["External HTTPS Gateway + IAP (gke-l7-global-external-managed)"]
    Router["Adaptive Model Router (Rules / Optional Gemini Decisions API)"]
    InfGW["GKE Inference Gateway (gke-l7-rilb Internal VIP)"]
    EPP["llm-d Endpoint Pickers (v1.1.0 Prefix-Cache & KV-Cache Aware)"]
    Tier2TPU["Tier 2 Fast Primary: FAST_MODEL on TPU v6e-4 (TorchTPU)"]
    Tier2GPU["Tier 2 Fast Fallback: FAST_MODEL on 4x L4/A100 GPU (Pod Snapshots)"]
    Tier1TPU["Tier 1 Reasoning Primary: REASONING_MODEL on TPU v6e-16 LWS (TorchTPU)"]
    Tier1GPU["Tier 1 Reasoning Fallback: REASONING_MODEL on 2x8 H100/A100 LWS (Pod Snapshots)"]
    Agents["Agent Substrate Sandbox Fleet (gVisor + Pod Snapshots + PVC + Headless Chrome + MCP)"]

    Surface -->|"HTTPS + IAP"| ExtGW
    ExtGW --> Router
    Agents -->|"Zero-Trust NetworkPolicy"| Router
    Agents -->|"Zero-Trust NetworkPolicy"| InfGW
    Router -->|"Fast / Tool-Call & Deep Reasoning"| InfGW
    InfGW <-->|"ext-proc :9002"| EPP
    InfGW -->|"95% Primary"| Tier2TPU
    InfGW -.->|"5% / Spillover"| Tier2GPU
    InfGW -->|"95% Primary"| Tier1TPU
    InfGW -.->|"5% / Spillover"| Tier1GPU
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

- Enable **GKE Pod Snapshots** before running `deploy-ap.sh` or
  `deploy-standard.sh`.

  ```shell
  export TF_VAR_cluster_addons_pod_snapshot_enabled="true"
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
  for `llm-inference-sa` on the model weights bucket, Pallas cache bucket, vLLM
  snapshots bucket, and Hugging Face Secret Manager secret, plus GKE service
  agent IAM for the Pod Snapshot controller.
- Global external static IP, Cloud Endpoints DNS
  (`llm-router.<cluster>.endpoints.<project>.cloud.goog`), Google-managed SSL
  certificate, and `roles/iap.httpsResourceAccessor` for `domain:<iap_domain>`.
- Cloud Monitoring dashboard for vLLM latency/throughput, Adaptive Model Router
  decisions, NVIDIA DCGM, Cloud TPU duty cycle, and gVisor Agent Substrate
  sandboxes.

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
  export TF_VAR_reasoning_model="${TF_VAR_reasoning_model:-deepseek-ai/DeepSeek-V4-Pro}"
  ```

  ```shell
  export TF_VAR_fast_model="${TF_VAR_fast_model:-google/gemma-4-31b-it}"
  ```

- Set the IAP domain.

  ```shell
  export TF_VAR_iap_domain="${TF_VAR_iap_domain:-gcp.solutions}"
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

### Tier 2: Download `FAST_MODEL`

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

### Tier 1: Download `REASONING_MODEL`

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
  export INFERENCE_GATEWAY_URL="http://$(terraform -chdir="${TF_DIR}" output -raw internal_gateway_ip)"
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

- Apply the Agent Substrate gVisor Sandbox Fleet and Zero-Trust `NetworkPolicy`.

  ```shell
  kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation"
  ```

- Check the `llm-inference` namespace resources.

  ```shell
  kubectl get gateway,inferencepool,httproute,gcpbackendpolicy,podmonitoring,podsnapshotpolicy,lws,deploy,pods -n llm-inference
  ```

- Check the `agent-substrate` namespace resources.

  ```shell
  kubectl get pods,pvc,networkpolicy,podsnapshotpolicy -n agent-substrate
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

### 2. Verify Adaptive Model Router tiering & GPU fallback (in-cluster)

- Get the `antigravity-actor` pod name.

  ```shell
  export ACTOR_POD="$(kubectl get pod -n agent-substrate -l app.kubernetes.io/name=antigravity-actor -o jsonpath='{.items[0].metadata.name}')"
  ```

- Verify the Adaptive Model Router `/v1/models` endpoint.

  ```shell
  kubectl exec -n agent-substrate "${ACTOR_POD}" -c antigravity-actor -- python3 -c 'import urllib.request; print(urllib.request.urlopen("http://adaptive-model-router.llm-inference.svc.cluster.local:8080/v1/models", timeout=5).read().decode())'
  ```

- Verify Fast / Tool-Call Tier routing (`FAST_MODEL`).

  ```shell
  kubectl exec -n agent-substrate "${ACTOR_POD}" -c antigravity-actor -- python3 -c 'import json, urllib.request; req = urllib.request.Request("http://adaptive-model-router.llm-inference.svc.cluster.local:8080/v1/chat/completions", data=json.dumps({"model": "auto", "messages": [{"role": "user", "content": "Say hello"}]}).encode(), headers={"Content-Type": "application/json", "X-Model-Tier": "fast"}); r = urllib.request.urlopen(req, timeout=60); print(r.headers.get("X-Routed-Model"), r.read().decode())'
  ```

- Verify Deep Reasoning Tier routing (`REASONING_MODEL`).

  ```shell
  kubectl exec -n agent-substrate "${ACTOR_POD}" -c antigravity-actor -- python3 -c 'import json, urllib.request; req = urllib.request.Request("http://adaptive-model-router.llm-inference.svc.cluster.local:8080/v1/chat/completions", data=json.dumps({"model": "auto", "messages": [{"role": "user", "content": "Design a multi-region failover architecture step by step"}]}).encode(), headers={"Content-Type": "application/json"}); r = urllib.request.urlopen(req, timeout=60); print(r.headers.get("X-Routed-Model"), r.read().decode())'
  ```

### 3. Verify zero-trust isolation from the gVisor sandbox

- Confirm the GCP Metadata Server (`169.254.169.254`) is blocked by Dataplane V2
  `NetworkPolicy`.

  ```shell
  kubectl exec -n agent-substrate "${ACTOR_POD}" -c antigravity-actor -- python3 -c 'import urllib.request; urllib.request.urlopen("http://169.254.169.254/computeMetadata/v1/", timeout=3)'
  ```

### 4. Open the Cloud Monitoring dashboard

Terraform provisions the **Tiered LLM Serving & Agent Substrate** Cloud
Monitoring dashboard with vLLM TTFT/TPOT/token throughput/KV-cache, Adaptive
Model Router decisions, NVIDIA DCGM GPU utilization, Cloud TPU duty cycle, and
running gVisor Agent Substrate sandboxes.

- Get the Cloud Monitoring dashboard URL from Terraform outputs.

  ```shell
  terraform -chdir="${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-tiered-torchtpu-fallback/terraform" output -raw monitoring_dashboard_url
  ```

## Clean up (Teardown everything)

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
