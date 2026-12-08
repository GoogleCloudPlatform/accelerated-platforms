# Agent Substrate Zero-Trust Isolation

Dataplane V2 (`CiliumNetworkPolicy`) network isolation manifests for Agent
Substrate coding agents running in gVisor (`runsc`) sandboxes.

## Policy Summary

- **Selector**: Pods in `agent-substrate` with `workload: substrate-agent` and
  `sandbox.gke.io/runtime: gvisor`.
- **Allowed Egress**:
  - `kube-dns` in `kube-system` (UDP/TCP 53).
  - Private GKE Inference Gateway internal VIP (`gke-l7-rilb`) on TCP 80/443
    (update `10.0.0.10/32` to the reserved `llm-tiered-inference-gateway-ip`
    address).
- **Explicitly Denied Egress**:
  - GCP Metadata Server (`169.254.169.254/32` and `169.254.0.0/16`).
  - Kubernetes control plane (`kube-apiserver` entity).
- **GKE Pod Snapshots (Fast Suspend/Resume)**:
  - `PodSnapshotStorageConfig` (`agent-substrate-pod-snapshots`) and
    `PodSnapshotPolicy` (`agent-substrate-gvisor-snapshot-policy`) enable
    whole-pod cooperative checkpoint/restore for gVisor (`runsc`) agent
    sandboxes.

## Validation & Deployment

Configure the target namespace in `namespace.env` (`AGENT_SUBSTRATE_NAMESPACE`,
default `agent-substrate`), then validate and apply:

```bash
kubectl apply --dry-run=client --validate=false -k .
kubectl apply -k .
```
