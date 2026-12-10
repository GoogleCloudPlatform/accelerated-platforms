# Tiered LLM Serving Recipe (TorchTPU v6e + NVIDIA GPU Fallback)

Production-grade, two-tier LLM serving stack optimized for coding agents using
`llm-d`, `LeaderWorkerSet` (LWS), and GKE Inference Gateway (`gke-l7-rilb`) with
Endpoint Picker (EPP) prefix-cache-aware routing.

## Architecture

| Tier                | Model                                             | Primary Hardware (TorchTPU)                                                | Fallback Hardware (CUDA vLLM)                                                              | InferencePools                               |
| ------------------- | ------------------------------------------------- | -------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------ | -------------------------------------------- |
| **Reasoning model** | `REASONING_MODEL` (`deepseek-ai/DeepSeek-V4-Pro`) | Multi-host TPU v6e `2x4` LWS (`size: 2`, TP=8, PP=2, `tpu-v6e-2x4-strict`) | Multi-node 8× NVIDIA H100/A100 LWS (`size: 2`, TP=8, PP=2, `gpu-h100-80gb-high-x8-strict`) | `reasoning-tpu-pool` -> `reasoning-gpu-pool` |
| **Fast model**      | `FAST_MODEL` (`google/gemma-4-31b-it`)            | Single-host TPU v6e `2x2` LWS (`size: 1`, TP=4, `tpu-v6e-2x2-strict`)      | Single-node 4× NVIDIA L4/A100 Deployment (TP=4, `gpu-l4-24gb-x4-strict`)                   | `fast-tpu-pool` -> `fast-gpu-pool`           |

### ComputeClass & Failover Separation

- **Intra-accelerator elasticity** is handled by model-agnostic `ComputeClass`
  manifests under
  `platforms/gke/base/core/custom_compute_class/templates/manifests/`
  (`tpu-v6e-2x4-strict`, `tpu-v6e-2x2-strict`, `gpu-h100-80gb-high-x8-strict`,
  `gpu-l4-24gb-x4-strict`), each configured with
  `nodePoolAutoCreation.enabled: true` and `whenUnsatisfiable: DoNotScaleUp`
  (Reservation -> On-Demand -> DWS FlexStart -> Spot).
- **Cross-accelerator TPU -> GPU fallback** is handled at the GKE Inference
  Gateway layer via `HTTPRoute` weighted `backendRefs` (`95%` primary warm TPU
  pool, `5%` warm GPU spillover pool, plus `X-Accelerator-Override: gpu` for
  deterministic drain/failover) and per-pool EPP ext-proc schedulers
  (`prefix-cache-scorer`, `kv-cache-utilization-scorer`, `queue-scorer`).

### Enterprise Security & Storage

- **Workload Identity Federation**: `llm-inference-sa` binds to a GCP IAM
  service account for GCS and Secret Manager access (zero static keys).
- **Secret Manager CSI**: `hf-token-spc` (`SecretProviderClass`) mounts the
  Hugging Face token from Secret Manager.
- **GCS FUSE**: Read-only model weights (`/gcs`) and read-write persistent
  Pallas compilation cache (`PALLAS_CACHE_DIR=/mnt/pallas-cache`).
- **GKE Pod Snapshots**: `manifests/podsnapshot/` defines
  `PodSnapshotStorageConfig` (`vllm-serving-pod-snapshots`) and
  `PodSnapshotPolicy` (`vllm-gpu-fallback-snapshot-policy`) for cooperative
  `/proc/gvisor/checkpoint` suspend/resume of GPU fallback vLLM pods
  (`runtimeClassName: gvisor`).
- **Agent Substrate Isolation**: Pair with
  `platforms/gke/base/use-cases/agentic-ref-arch/kubernetes-manifests/agent-substrate-isolation/`
  to restrict gVisor (`runsc`) sandboxes strictly to the internal Gateway VIP.

### Observability & Hardware Telemetry

- **vLLM & EPP Metrics (GMP)**: `manifests/monitoring/pod-monitoring.yaml`
  scrapes `/metrics` on port `8000` (vLLM TTFT, TPOT, prompt/generation tokens,
  prefix-cache hit ratio, KV-cache utilization, queue depth) and port `9090`
  (EPP scheduler metrics) into Google Cloud Managed Service for Prometheus,
  preserving `llm_model`, `llm_tier`, and `llm_accelerator` labels.
- **NVIDIA DCGM & Cloud TPU System Metrics**: Collected natively by GKE managed
  monitoring (`--monitoring=SYSTEM,DCGM,TPU`) into Cloud Monitoring without an
  extra DaemonSet, providing GPU utilization/VRAM/tensor-pipe metrics
  (`DCGM_FI_DEV_*`) and TPU duty cycle/HBM metrics alongside vLLM telemetry.

## Validation & Deployment

### Option A: End-to-End Declarative Terraform (Recommended)

After provisioning the base GKE platform
(`inference-ref-arch/terraform/deploy-ap.sh` or `deploy-standard.sh`), apply
`terraform/` to declaratively provision the internal Gateway static IP, Pallas
cache and Pod Snapshot GCS buckets, direct Workload Identity Federation
(`principal://`, no GSA) IAM bindings, tiered serving stack, Adaptive Model
Router, gVisor Antigravity Actor Sandbox Fleet, and IAP-protected external HTTPS
Gateway (`https://llm-router.<cluster>.endpoints.<project>.cloud.goog`):

```bash
cd terraform
terraform init
terraform apply \
  -var="platform_default_project_id=<PROJECT_ID>" \
  -var="platform_default_region=<REGION>" \
  -var="platform_name=<PLATFORM_NAME>" \
  -var="resource_name_prefix=inf" \
  -var="iap_domain=<IAP_DOMAIN>"
```

### Option B: Standalone Kustomize Manifests

1. Configure the target namespace in `manifests/base/configmap-runtime.yaml`
   (`data.INFERENCE_NAMESPACE`, default `llm-inference`) and replace
   `PROJECT_ID` placeholders with your target GCP project and GCS buckets.
2. Apply core Custom ComputeClasses via
   `platforms/gke/base/core/custom_compute_class/`.
3. Validate and deploy the serving stack:

```bash
kubectl apply --dry-run=client --validate=false -k .
kubectl apply -k .
```
