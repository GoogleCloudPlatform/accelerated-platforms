# Multi-region llm-d behind one cross-region load balancer

This example deploys optimized [llm-d](https://llm-d.ai) inference pools in
several regions behind **one** cross-region internal Application Load Balancer,
and measures them against plain vLLM deployments in the same regions: setup from
scratch, spin-up and ready time, and the golden signals.

It builds on the shared
[Multi-region GKE inference foundation](/docs/platforms/gke/base/use-cases/inference-ref-arch/multi-region-gke-inference-foundation.md)
and consumes
[`terraform/multi-region`](/platforms/gke/base/use-cases/inference-ref-arch/terraform/multi-region/README.md)
(`provision.sh`, `teardown.sh`, `global_lb.sh`, and `helpers.sh`) for parallel
regional cluster provisioning, Shared VPC networking, GKE standalone NEG
exposure, and the cross-region internal Application Load Balancer.

For the full guide, including architecture, results, and analysis, see
[Multi-region llm-d with a global load balancer](/docs/platforms/gke/base/use-cases/inference-ref-arch/llmd/llmd-multi-region-global-load-balancing.md).

## Architecture

```mermaid
flowchart LR
  subgraph VPC["Shared VPC (one project)"]
    direction LR
    LB["Cross-region internal ALB<br/>one VIP per region<br/>service LB policy: WATERFALL_BY_REGION<br/>per-region IN_FLIGHT capacity"]
    subgraph R1["Region 1"]
      P1["llm-d router (Standalone Mode)<br/>Envoy + endpoint picker"]
      V1["vLLM pods x N"]
    end
    subgraph R2["Region 2"]
      P2["llm-d router (Standalone Mode)<br/>Envoy + endpoint picker"]
      V2["vLLM pods x N"]
    end
    C1["Clients in region 1"] --> LB
    C2["Clients in region 2"] --> LB
    LB -- "closest region with capacity" --> P1
    LB -- "spillover / spray" --> P2
    P1 -- "KV-cache-aware pod choice" --> V1
    P2 -- "KV-cache-aware pod choice" --> V2
  end
```

- **Cross-region choice (load balancer).** `terraform/multi-region/global_lb`
  (`global_lb.sh`, driven by `scripts/set-route.sh`) creates one global backend
  service per experiment arm. Its backends are the GKE standalone zonal NEGs
  (`<prefix>-<key>-<backend>`, exposed via `expose_service_neg` / `mr_neg_name`)
  of that arm in every region. A service load balancing policy selects the
  cross-region behavior:
  - `locality`: `WATERFALL_BY_REGION`. Traffic goes to the closest region until
    it reaches its capacity (`MR_LB_REGION_CAPACITY_INFLIGHT=32` under the
    default `MR_LB_BALANCING_MODE=IN_FLIGHT`, or `MR_LB_REGION_CAPACITY_QPS=6`
    when `MR_LB_BALANCING_MODE=RATE`), then spills over.
  - `capacity`: `WATERFALL_BY_REGION` with a low region capacity
    (`MR_LB_CAPACITY_MODE_INFLIGHT=8` under `IN_FLIGHT`, or
    `MR_LB_CAPACITY_MODE_QPS=1` under `RATE`). Intended to spill over early, so
    the load of one region is spread over every region's GPUs, trading
    cross-region latency for utilization (in our tests, the internal ALB kept
    80–90% of requests local regardless of target capacity; see the guide).
  - `zone-spray`: `SPRAY_TO_REGION`. Like `locality`, but each proxy spreads
    requests over every zone of the chosen region. Despite its name, it does not
    spread traffic across regions.
  - `preferred`: one region's backends are `PREFERRED`, so that region is used
    to capacity first.
- **Pod choice (llm-d).** In each region, the llm-d router runs in HA Standalone
  Mode (`router.proxy.mode: service`): a 2-replica Envoy proxy Deployment
  (`<release>-proxy`, exposed via standalone zonal NEGs on port 80 -> 8081, with
  `failOpen: true`, `preStop: sleep 20`, and zone topology spread) backed by a
  2-replica endpoint picker (`EPP`) StatefulSet (`priorityRouting`: primary
  `epp-0` + warm standby `epp-1` so ZMQ KV-cache state stays unified while
  eliminating the single point of failure). Both router workloads run under
  `PriorityClass/llm-mr-router` (`value: 100000`) with per-release
  `PodDisruptionBudget` (`minAvailable: 1`). The EPP selects the vLLM pod using
  KV cache events (precise prefix cache routing, `ppcr`) or an approximate
  prefix index (optimized baseline, `ob`), together with load. The load balancer
  health check is `GET /health` on the proxy's request listener (port 8081,
  `MR_ROUTER_REQUEST_PORT`): it goes through the EPP to a ready vLLM pod, so it
  also fails when the region has no ready model server. Backend services also
  configure `outlier_detection` (5 consecutive 5xx, 10 s interval, 30 s base
  ejection, 50% max ejection) to eject degraded endpoints before health-check
  thresholds trip. Each proxy NEG endpoint advertises its per-endpoint capacity
  directly (no artificial HPA multiplier), and `global_lb.sh` warns when a
  region has fewer than two zonal NEGs (`MR_REQUIRE_NEG_ENDPOINTS=true` fails
  fast if any attached NEG has zero endpoints). The router keeps the upstream
  chart's Envoy timeouts: 86400 s route timeout and 1000 s `ext_proc`
  `message_timeout` per endpoint picker exchange, so long streams are bounded by
  the load balancer's `MR_BACKEND_TIMEOUT_SEC` (3600 s).
- **Baseline.** The load balancer sends traffic straight to the plain vLLM pods'
  NEGs (`locality_lb_policy = "LEAST_REQUEST"` within each chosen region;
  `MR_BASELINE_LOCALITY_LB_POLICY=ROUND_ROBIN` reproduces the October 2026
  baseline runs), with the same cross-region policy and capacity but without an
  EPP. Both arms deploy a `PodDisruptionBudget` (`minAvailable: 1`) for the
  model servers.

> [!WARNING]
>
> The Terraform load balancer uses the zonal NEGs that exist when `set-route.sh`
> runs. GKE creates a standalone NEG in a zone only when the cluster has nodes
> there. A Pod that the HPA or the GPU ComputeClass later places in a new zone
> is Ready but gets no traffic until you re-run `set-route.sh` with the same
> arguments. For `llmd` this only matters if the router Pod moves; the router
> reaches model servers in every zone.

Both arms use the **same** pod spec, which is the pinned llm-d model server
recipe, along with the same vLLM image, accelerator, model, vLLM arguments, and
replica count. The only differences are the two vLLM flags that llm-d needs
(`--enable-scale-out` and `--kv-events-config`) and how requests reach the pods.

## Security and isolation

- No public endpoints. The cluster nodes and control planes are private, and
  `kubectl` uses the IAM-authenticated DNS endpoint. The only load balancer is
  internal and is reachable only from inside the VPC network.
- No secrets in the repository or in the cluster. The Hugging Face token is read
  from a local file and stored in Secret Manager. Weights, configuration, and
  the tokenizer are streamed from the regional Cloud Storage bucket with
  Workload Identity.
- Everything is pinned:
  - the llm-d commit (Kustomize bases, router values),
  - the router Helm chart (with OCI digest verification),
  - the endpoint picker, vLLM, inference-perf, and curl images (by digest).
    `main` branches are never referenced, because upstream changes such as
    `Deployment` → `DisaggregatedSet` silently break overlays.
- Clusters are labelled `created_by`, `acp_environment`, and `acp_example` for
  attribution in shared projects.

## Prerequisites

- `gcloud`, `kubectl`, `kustomize`, `helm` (v3), `terraform` (>= 1.8), `jq`,
  `python3` (with `PyYAML`), `git`, `envsubst`, and `curl`.
- A Hugging Face read token in `~/hftoken`, or set `MR_HF_TOKEN_FILE`.
- GPU capacity for `MR_ACCELERATOR_TYPE` in every region: up to
  `MR_HPA_MAX_REPLICAS` × `MR_GPU_COUNT` GPUs per region and arm. The GPU
  compute class falls back from on-demand to flex-start (which uses preemptible
  quota) when a region has no on-demand quota or capacity.

All settings are in [`mr.env`](mr.env). The defaults are 3 regions
(`us-central1`, `europe-west2`, `asia-southeast1`), RTX PRO 6000,
`Qwen/Qwen3-32B`, and 2 replicas per region that a Horizontal Pod Autoscaler
scales up to 4 on vLLM queue depth (`vllm:num_requests_waiting`) and active
request concurrency (`vllm:num_requests_running`). Fixed-replica A/B sweeps
(`run-experiment.sh` and `run-skew-experiment.sh`) automatically set
`MR_HPA_ENABLED=false` unless `--with-hpa` is passed; to reproduce the
two-region guide, also `export MR_REGION_KEYS="usc1 euw2"`.

## Run

```bash
cd platforms/gke/base/use-cases/inference-ref-arch/examples/llmd-multi-region
export MR_PROJECT_ID="<project>"
export MR_RUN_ID="setup-$(date -u +%Y%m%dT%H%M%SZ)"

# 1. Set up from scratch (timed): network, regional clusters (parallel),
#    benchmark infrastructure, and model staging (parallel).
scripts/deploy-all.sh

# 2. Measure each arm, back to back: baseline and llm-d (ppcr, ob), locality
#    and capacity modes (fixed replicas by default; pass --with-hpa to autoscale).
#    Placeholder pods keep the GPU nodes between the arms
#    (delete-arm.sh --hold-gpus); the last arm releases them.
export MR_RUN_ID="exp-$(date -u +%Y%m%dT%H%M%SZ)"
scripts/run-experiment.sh

# 3. Optional: all load from one region (defaults to first region in MR_REGION_KEYS,
#    usc1), locality vs capacity (the published skew table used
#    MR_LB_BALANCING_MODE=RATE --region-capacity-qps 3 --modes "locality zone-spray").
export MR_RUN_ID="skew-$(date -u +%Y%m%dT%H%M%SZ)"
scripts/run-skew-experiment.sh --modes "locality capacity"

# 4. Optional: scale-out. Load from every region at about twice the capacity
#    of MR_REPLICAS_PER_REGION, so that the HPA scales each region out to
#    MR_HPA_MAX_REPLICAS, then a cool-down; records the autoscaling timeline.
export MR_RUN_ID="scale-$(date -u +%Y%m%dT%H%M%SZ)"
scripts/run-scale-experiment.sh

# 5. Tear everything down.
scripts/teardown-all.sh
```

Each step can also be run individually:

- `scripts/deploy-all.sh [--dry-run] [--regions-only]` (delegates regional
  provisioning to `../../terraform/multi-region/provision.sh --parallel` and
  parallel model staging to `stage_hf_model`)
- `scripts/deploy-arm.sh <baseline|llmd>`
- `scripts/set-route.sh --backend <baseline|ppcr|ob|fc> --lb-mode <locality|capacity|zone-spray|preferred>`
- `scripts/run-benchmark.sh --arm <label> --workload <shared-prefix|chat>`
- `scripts/delete-arm.sh <arm> [--hold-gpus]`
- `bench/record_scaling.py`: records HPA, Deployment, pod, and GPU node state
  per region every 15 s (used by `run-scale-experiment.sh`).
- `bench/scale_report.py`: client-side golden signals per stage, the autoscaling
  timeline, per-pod scale-out latency, and server-side signals from Managed
  Service for Prometheus.

To add a region to a running environment, add its key to `MR_REGION_KEYS`,
`MR_REGION`, and `MR_CIDR_INDEX` in `mr.env`, then run `scripts/deploy-all.sh`
(existing regions skip already-staged models via
`stage_hf_model --skip-existing`). The next `scripts/deploy-arm.sh` deploys the
arm in the new region and adds its NEGs and VIP to the global load balancer.
Until then, `scripts/set-route.sh` fails because the active arm has no NEGs in
that region.

Don't edit the scripts while a run is in progress: bash reads scripts
incrementally.

Results are written under `${MR_WORK_DIR}/results`, outside the repository:

- `timings/<run>.jsonl`: one record per stage, written by `mr_stage`.
- `startup/<run>/<arm>/<region>/`: pods, nodes, events, vLLM logs, and markers,
  for the spin-up timeline.
- `runs/<run>/<arm>/<workload>/<client-region>/`: inference-perf reports.
- `gateway/*.json`: the Gateway VIPs, the active backend, and the load balancing
  mode.
- `scale/<run>/`: the autoscaling recording and the final HPA, Deployment, pod,
  and event state per region.

## Optional: GKE Pod snapshots

With `MR_POD_SNAPSHOTS_ENABLED=true`, `deploy-arm.sh` bootstraps each region
using a dedicated 1-replica `*-snap-src` Deployment
(`acp-mr/arm=llmd-snapshot-source`, excluded from EPP routing) that shares
`acp-mr/snapshot-group: llmd-decode` with the serving Deployment. The source pod
sends a warm-up completion, triggers `/proc/gvisor/checkpoint`, and only creates
`/tmp/pod-snapshot-ready` (which gates `startupProbe`) after checkpoint/restore
returns. Once the `PodSnapshot` reaches `AllSnapshotsAvailable`, `deploy-arm.sh`
deletes `*-snap-src` and rolls out the serving Deployment in place (never
deleting an active serving Deployment) with `/health` `livenessProbe` active
after startup and `memory` request=limit (`140Gi`). Single-GPU pods
(`MR_GPU_COUNT=1`, `MR_TENSOR_PARALLEL_SIZE=1`) are enforced fail-fast. In the
scale-out test, a restored replica was Ready 26–41 s after it was scheduled; a
cold one took 3:10–5:01.

```bash
export MR_POD_SNAPSHOTS_ENABLED=true
# Snapshot bucket and IAM (online_gpu), and the cluster feature, across regions:
ACP_DEPLOY_CORE_PLATFORM=false scripts/deploy-all.sh --regions-only
# Zero-downtime bootstrap (1-replica *-snap-src per region, then serving replicas restored):
scripts/deploy-arm.sh llmd --backend ob
```

- Model servers run in GKE Sandbox (gVisor). The container spec can't contain
  pod-specific values (GKE restores a container only into identical arguments),
  so the KV events argument is removed. Use the optimized baseline router
  (`--backend ob`): precise prefix cache routing needs KV events with a per-pod
  identity.
- `deploy-arm.sh` records a hash of the pod template on the `PodSnapshotPolicy`,
  and deletes the old snapshots when the pod spec changes.
- Snapshots stay in the regional bucket for the next deployment. They're about
  66 GiB per region; `teardown-all.sh` deletes them.

## EPP flow control

The pinned upstream llm-d `flow-control` router release
(`guides/flow-control/router/flow-control.values.yaml` at `MR_LLMD_GIT_REF`) is
enabled by default (`MR_LLMD_FLOW_CONTROL=true`) and exposed as backend `fc`
(`scripts/set-route.sh --backend fc`). Set `MR_LLMD_FC_MAX_CONCURRENCY` to
override the upstream `concurrency-detector` default (`132`) for your hardware
and model.

- **Design flexibility on one shared GPU pool**: Upstream `flow-control`
  configures three priority bands (`priority: 100` for latency-sensitive
  interactive traffic, `priority: 0` for standard requests, and `priority: -10`
  for background or batch jobs) with round-robin fairness and FCFS ordering,
  letting teams co-locate mixed SLAs on the same regional GPU fleet without
  splitting clusters.
- **Measured latency gains under burst load**: Holding excess requests in EPP
  prevents vLLM batch saturation and KV-cache eviction. In a live 140-request
  burst (`Qwen/Qwen3-32B`), capping Wave 1 admission at 116 requests lowered
  Wave 1 p50 latency by 0.60 s (7.70 s vs. 8.30 s without flow control).
- **Seamless end-customer experience**: Overflow requests drain cleanly in Wave
  2 (`140/140` HTTP 200, zero dropped streams) while `GET /health :8081` probes
  bypass the queue in 6.5–13.3 ms, so the cross-region load balancer keeps busy
  regions healthy and spills over smoothly. Because EPP queues overflow upstream
  (`vllm:num_requests_waiting` stays near `0`), HPA scales on
  `vllm:num_requests_running` (configured in `hpa.tpl.yaml`) or EPP queue-depth
  metrics.

See the
[three-region scale-out guide](/docs/platforms/gke/base/use-cases/inference-ref-arch/llmd/llmd-multi-region-scale-out.md)
for the measurements and the pitfalls.
