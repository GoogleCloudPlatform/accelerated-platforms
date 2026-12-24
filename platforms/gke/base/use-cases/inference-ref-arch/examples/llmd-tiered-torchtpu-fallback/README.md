# Tiered LLM Serving Recipe (TorchTPU v6e + NVIDIA GPU Fallback)

Two-role LLM serving stack for coding agents using `llm-d`, `LeaderWorkerSet`
(LWS), GKE Inference Gateway (`gke-l7-rilb`), and a streaming
`adaptive-model-router` with TPU-to-GPU failover and per-tier circuit breaking.

## Architecture

| Model Role          | Model                                             | Primary Hardware (TorchTPU)                                                          | Fallback Hardware (CUDA vLLM)                                                                     | InferencePools                               |
| ------------------- | ------------------------------------------------- | ------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------- | -------------------------------------------- |
| **Reasoning model** | `REASONING_MODEL` (`deepseek-ai/DeepSeek-V4-Pro`) | Multi-host TPU v6e `8x8` LWS (`size: 16`, DP=16, TP=4, EP=64, `tpu-v6e-8x8-strict`)  | Multi-node 8× NVIDIA H100 80GB LWS (`size: 2`, TP=8, PP=2, `gpu-h100-80gb-high-x8`)               | `reasoning-tpu-pool` -> `reasoning-gpu-pool` |
| **Fast model**      | `FAST_MODEL` (`google/gemma-4-31b-it`)            | Single-host TPU v6e `2x2` LWS (`replicas: 2`, `size: 1`, TP=4, `tpu-v6e-2x2-strict`) | Single-node 1× NVIDIA RTX PRO 6000 96GB Deployment (TP=1, `bfloat16`, `gpu-rtx-pro-6000-96gb-x1`) | `fast-tpu-pool` -> `fast-gpu-pool`           |

Both fast-tier pools enforce `--max-model-len=16384` so requests are accepted
identically on TPU and the RTX PRO 6000 GPU fallback.

### ComputeClass & Failover Separation

- **Intra-accelerator elasticity** is handled by model-agnostic `ComputeClass`
  manifests under
  `platforms/gke/base/core/custom_compute_class/templates/manifests/`, each with
  `nodePoolAutoCreation.enabled: true` and a Reservation -> On-Demand -> DWS
  FlexStart -> Spot priority order:
  - TPU pools use `tpu-v6e-8x8-strict` and `tpu-v6e-2x2-strict`, which set
    `whenUnsatisfiable: DoNotScaleUp`.
  - GPU fallback pools use the shared `gpu-h100-80gb-high-x8` and
    `gpu-rtx-pro-6000-96gb-x1` classes, which do not set `whenUnsatisfiable`.
- **Cross-accelerator TPU -> GPU failover** lives in `adaptive-model-router`:
  - The primary `HTTPRoute` rule sends 100% of traffic to the TPU pool.
  - A deterministic `X-Accelerator-Override: gpu` rule matches both
    `/v1/chat/completions` and `/v1/completions` and routes 100% to the GPU
    pool.
  - On HTTP `502`, `503`, `504`, or upstream connection failure (before any
    response bytes are sent), the router retries once with
    `X-Accelerator-Override: gpu`, tracks a per-tier circuit breaker (default: 3
    consecutive failures, 30 s cool-down), exposes `X-Served-Accelerator` and
    `X-Fallback-Used` response headers, and increments
    `adaptive_router_fallbacks_total` in `/metrics`.
  - Requests that bypass `adaptive-model-router` and call the internal Gateway
    VIP directly receive no automatic TPU-to-GPU failover.
  - Each `InferencePool` is fronted by a 2-replica `llm-d` Endpoint Picker
    (`v1.1.0`, protected by a `PodDisruptionBudget`) using
    `prefix-cache-scorer`, `kv-cache-utilization-scorer`, and `queue-scorer`.

### Enterprise Security & Storage

- **Direct Workload Identity Federation**: `llm-inference-sa` uses direct
  `principal://` IAM bindings (no GCP IAM service account) with
  `roles/storage.objectViewer` on the read-only model weights bucket,
  `roles/storage.objectUser` on the Pallas cache and vLLM snapshot buckets, and
  `roles/secretmanager.secretAccessor` on the model token secret.
- **Secret Manager CSI**: `hf-token-spc` (`SecretProviderClass`) mounts the
  model access token from Secret Manager.
- **Storage & Streaming**: TPU v6e pods mount model weights (`/gcs`) and the
  persistent Pallas compilation cache (`/mnt/pallas-cache`) via GCS FUSE. GPU
  fallback pods stream weights directly from GCS using Run:ai Model Streamer.
- **GKE Pod Snapshots**: `manifests/podsnapshot/` enables cooperative
  `/proc/gvisor/checkpoint` suspend/resume on the single-node
  `fast-gpu-fallback` Deployment only (multi-node LWS snapshots are not
  enabled). Apply the `vllm-podsnapshot-fast-restore/node-setup` prerequisite
  before relying on GPU Pod Snapshots.
- **Network Isolation**: `NetworkPolicy` manifests restrict ingress to
  `adaptive-model-router` and model servers in the inference namespace, and
  `platforms/gke/base/use-cases/agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation/`
  provides a default-deny egress `NetworkPolicy` alongside a single-replica
  gVisor placeholder actor (`antigravity-actor`, not a fleet, does not trigger a
  checkpoint).

### Observability & Hardware Telemetry

- **vLLM, EPP, and Router Metrics (GMP)**:
  `manifests/monitoring/pod-monitoring.yaml` and
  `adaptive-model-router/pod-monitoring.yaml` scrape `/metrics` from vLLM
  (`:8000`), EPP (`:9090`), and `adaptive-model-router` (`:8080`).
- **Cloud Monitoring Dashboard & Alerts**: `terraform/dashboard.tf` and
  `terraform/alerts.tf` provision a dashboard (vLLM latency/throughput,
  KV-cache, router decisions, TPU vs GPU traffic split, EPP readiness/latency,
  DCGM GPU utilization, TPU duty cycle, and placeholder actor pods) and alert
  policies for open TPU circuit breakers, high GPU fallback rate, and high vLLM
  waiting queues.

## Validation & Deployment

See the full end-to-end guide in
[docs/platforms/gke/base/use-cases/inference-ref-arch/tiered-llm-serving/README.md](/docs/platforms/gke/base/use-cases/inference-ref-arch/tiered-llm-serving/README.md).

### Option A: Automated Infrastructure Script (`deploy-tiered-llm.sh`)

After setting `TF_VAR_iap_domain` (and optional `TF_VAR_reasoning_model` /
`TF_VAR_fast_model`), run `./deploy-tiered-llm.sh` to provision the GKE
Autopilot platform and Terraform GCP resources, then follow the guide to export
Terraform outputs, download the models, run `configure_deployment.sh`, and apply
the Kustomize overlays:

```bash
./deploy-tiered-llm.sh
```

### Option B: Step-by-Step Terraform + Kustomize

1. Apply `terraform/` to provision **GCP infrastructure only** (internal and
   external static IPs, Pallas cache and Pod Snapshot GCS buckets, direct
   `principal://` IAM bindings, Google-managed SSL certificate, Cloud Endpoints
   DNS, host-scoped IAP access, Cloud Monitoring dashboard, and alert policies).
2. Export the Terraform outputs and run
   `platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/tiered-llm-serving/configure_deployment.sh`
   to generate `runtime.env`, `hf-token-secrets.yaml`, `deployment.env`,
   `namespace.env`, and `mcp-config.json`.
3. Validate and deploy the Kustomize overlays:

```bash
kubectl kustomize .
```

```bash
kubectl apply -k .
```
