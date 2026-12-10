# Agent Substrate Zero-Trust Isolation

Standard Kubernetes `NetworkPolicy` isolation manifests and a placeholder
single-replica gVisor (`runsc`) actor (`antigravity-actor`) for validating
egress isolation and in-cluster routing to the tiered LLM serving stack.

## Deployed Workload (Placeholder)

- **Deployment**: `antigravity-actor` (1 replica, `runtimeClassName: gvisor`,
  `automountServiceAccountToken: false`, `ReadWriteOnce` PVC).
- **Placeholder scope**: The container runs `sleep infinity` on a pinned
  `python:3.12.10-slim` image alongside a pinned `chromedp/headless-shell`
  sidecar for connectivity and isolation testing. It is not a multi-replica
  fleet and does not write to `/proc/gvisor/checkpoint` to trigger a Pod
  Snapshot automatically.

## Policy Summary (`NetworkPolicy/agent-substrate-sandbox-zero-trust`)

- **Selector**: Pods in the configured `AGENT_SUBSTRATE_NAMESPACE` with label
  `app.kubernetes.io/component: agent-sandbox`.
- **Policy Type**: Default-deny egress (`policyTypes: [Egress]`) with three
  explicit allow rules:
  - DNS resolution to `kube-dns` in `kube-system` and GKE NodeLocal DNSCache
    (`169.254.20.10/32`) on UDP/TCP 53.
  - `adaptive-model-router` in the configured `INFERENCE_KUBERNETES_NAMESPACE`
    on TCP 8080 (gets automatic TPU-to-GPU failover and circuit breaking).
  - Private GKE Inference Gateway internal VIP (`INTERNAL_GATEWAY_IP/32`) on TCP
    80/443 (direct gateway path; bypasses `adaptive-model-router` and receives
    no automatic TPU-to-GPU failover).
- **Implicitly Denied Egress**:
  - GCP Metadata Server (`169.254.169.254/32`).
  - Kubernetes API server and all other cluster or internet destinations.

## Pod Snapshot Policy

`PodSnapshotStorageConfig` (`agent-substrate-pod-snapshots`) and
`PodSnapshotPolicy` (`agent-substrate-gvisor-snapshot-policy`) are included as
policy scaffolding for gVisor workloads. Because the placeholder actor does not
trigger `/proc/gvisor/checkpoint`, no snapshot is created until a real actor
process writes to `/proc/gvisor/checkpoint`.

## Validation & Deployment

Generate `namespace.env` and `mcp-config.json` via `configure_deployment.sh`
(from
`platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/tiered-llm-serving/configure_deployment.sh`),
then validate and apply:

```bash
kubectl kustomize .
```

```bash
kubectl apply -k .
```
