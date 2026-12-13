# Online inference using vLLM with GKE Pod snapshots and GPUs on Google Kubernetes Engine (GKE)

This document implements online inference using GPUs on Google Kubernetes Engine
(GKE) with
[GKE Pod snapshots](https://cloud.google.com/kubernetes-engine/docs/concepts/pod-snapshots),
which restore new vLLM replicas from a memory image of a replica that has
already finished starting up.

A vLLM replica spends minutes starting up even after its weights are loaded: it
profiles memory, compiles kernels, captures CUDA graphs, and allocates its KV
cache. That work is identical on every replica. A Pod snapshot captures the
result once, with the weights already in GPU memory, and every later replica
resumes from it instead of repeating it.

| Model, GPU                            | Cold start, `v0.26.0` (Autopilot) | Cold start, `v0.19.1` (Standard) | Restore first response, `v0.26.0` (Autopilot) | Restore first response, `v0.19.1` (Standard) | Restore `Ready` (`v0.26.0` / `v0.19.1`) |
| ------------------------------------- | --------------------------------- | -------------------------------- | --------------------------------------------- | -------------------------------------------- | --------------------------------------- |
| Llama 3.1 8B, NVIDIA L4               | 162 s                             | 433 s                            | **28.2 s**                                    | **26 to 29 s**                               | 17 s / 12 to 15 s                       |
| Llama 3.1 8B, NVIDIA H100 80GB        | 68 s                              | 168 s                            | **41.0 s**                                    | **46 to 52 s**                               | 8 s / 5 to 9 s                          |
| Gemma 4 31B, NVIDIA H100 80GB         | 240 s                             | 224 s                            | **53.3 to 56.3 s**                            | **36 to 38 s**                               | 13 to 14 s / 3 to 5 s                   |
| Gemma 4 31B, NVIDIA RTX Pro 6000 96GB | 215 s                             | 210 s                            | **104.9 s**                                   | **35 to 43 s**                               | 41 s / 7 to 20 s                        |

Times are seconds from when the Pod was scheduled onto a Spot GPU node created
during the validation (with one H100 restore on a flex-start VM when Spot
capacity ran out), so they exclude waiting for GPU capacity. Note that both the
vLLM version and the GKE cluster mode differ between the two measurement
columns: the `v0.26.0` numbers were measured on GKE Autopilot
(`1.36.4-gke.2046002`) in `us-central1` across all four overlays, while the
`v0.19.1` multi-node numbers were measured on GKE Standard
(`1.36.4-gke.1391000`) in `europe-west4` (2 new nodes on L4, 8 new nodes plus 2
reused nodes at 34.4 to 34.6 s on RTX Pro 6000, and 3 restores per model on
H100). A restored replica reports `Ready` before it can serve. The first
successful response is the time that matters.
[Measure the restore](#measure-the-restore) explains how the numbers were
measured and how to reproduce them.

This example is built on top of the
[GKE Inference reference architecture](/docs/platforms/gke/base/use-cases/inference-ref-arch/README.md).
For the architecture, the design rationale, and guidance on when to use Pod
snapshots, see the
[GKE Pod snapshots inference reference architecture](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-gpu/vllm-podsnapshots-reference-architecture.md).

## Choose a path

This guide provides two paths. Both use the same cluster preparation and the
same measurement steps.

| Path                                                                                         | Model, GPU                                                | Weight loader              | What it demonstrates                                                                 |
| -------------------------------------------------------------------------------------------- | --------------------------------------------------------- | -------------------------- | ------------------------------------------------------------------------------------ |
| [A: Pod snapshots](#path-a-pod-snapshots-on-nvidia-l4-or-h100)                               | Llama 3.1 8B, NVIDIA L4 or NVIDIA H100 80GB               | Hugging Face Hub           | The snapshot mechanism without staging weights in Cloud Storage first                |
| [B: Pod snapshots and Run:ai Model Streamer](#path-b-pod-snapshots-and-runai-model-streamer) | Gemma 4 31B, NVIDIA H100 80GB or NVIDIA RTX Pro 6000 96GB | Run:ai Model Streamer, GCS | The production composition: a fast cold start, then scale-out in well under a minute |

Path A is the quickest way to see a restore. Path B is the pattern to adopt when
you already serve with the
[Run:ai Model Streamer](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-gpu/vllm-with-runai-model-streamer.md)
and want scale-out to stop repeating the cold start.

## Before you begin

- The
  [GKE Inference reference implementation](/platforms/gke/base/use-cases/inference-ref-arch/terraform/README.md)
  is deployed and configured.

- The cluster is running GKE version `1.35.3-gke.1234000` or later (validated on
  `1.36.4-gke.2046002` for GKE Autopilot and `1.36.4-gke.1391000` for GKE
  Standard).

- Get access to the model.

  - Accept the terms of the license on the Hugging Face model page.
    - Path A:
      [**meta-llama/Llama-3.1-8B-Instruct**](https://huggingface.co/meta-llama/Llama-3.1-8B-Instruct)
    - Path B:
      [**google/gemma-4-31b-it**](https://huggingface.co/google/gemma-4-31b-it)

- Ensure your
  [Hugging Face Hub **Read** access token](/platforms/gke/base/core/huggingface/initialize/README.md)
  has been added to Secret Manager.

## Create and configure the Google Cloud resources

- Deploy the online GPU resources.

  ```shell
  export TF_PLUGIN_CACHE_DIR="${ACP_REPO_DIR}/.terraform.d/plugin-cache"
  cd ${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/online_gpu && \
  rm -rf .terraform/ terraform.tfstate* && \
  terraform init && \
  terraform plan -input=false -out=tfplan && \
  terraform apply -input=false tfplan && \
  rm tfplan
  ```

  When `cluster_addons_pod_snapshots_enabled` is `true` (enabled by the
  `inference-ref-arch` `deploy-standard.sh` and `deploy-ap.sh` scripts, or via
  the deprecated `ira_online_gpu_pod_snapshots_enabled` fallback variable),
  deploying `terraform/online_gpu` creates a dedicated Cloud Storage bucket for
  Pod snapshots (`*-pod-snapshots`) with hierarchical namespace enabled and soft
  delete disabled (`retention_duration_seconds = 0`), and grants
  `roles/storage.objectUser` on that bucket to both the workload's Kubernetes
  service account and the GKE service agent
  (`service-${project_number}@container-engine-robot.iam.gserviceaccount.com`).
  If you are upgrading an existing deployment, re-run `core/initialize` and the
  cluster terraservice with `TF_VAR_cluster_addons_pod_snapshots_enabled=true`
  (or pass `-var="ira_online_gpu_pod_snapshots_enabled=true"`) before
  re-applying `terraform/online_gpu` so the existing snapshot bucket is
  preserved.

## Verify the cluster for Pod snapshots

The GKE Pod Snapshots add-on (`addons_config.pod_snapshot_config`) is controlled
by `cluster_addons_pod_snapshots_enabled` (which defaults to `false` in the core
platform and is set to `true` by the `inference-ref-arch` `deploy-standard.sh`
and `deploy-ap.sh` scripts) when the cluster is created by the core cluster
terraservices (`core/container_cluster` and `core/container_cluster_ap`). The
workload requests `runtimeClassName: gvisor`, and node auto-provisioning creates
GKE Sandbox GPU nodes for it through the custom compute class. No node pool
needs to be created by hand.

- Source the environment configuration.

  ```shell
  source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"
  ```

- Confirm that the Pod snapshot resources are available.

  ```shell
  kubectl get crd podsnapshots.podsnapshot.gke.io podsnapshotpolicies.podsnapshot.gke.io podsnapshotstorageconfigs.podsnapshot.gke.io
  ```

  The output is similar to the following:

  ```text
  NAME                                           CREATED AT
  podsnapshots.podsnapshot.gke.io                ####-##-##T##:##:##Z
  podsnapshotpolicies.podsnapshot.gke.io         ####-##-##T##:##:##Z
  podsnapshotstorageconfigs.podsnapshot.gke.io   ####-##-##T##:##:##Z
  ```

- Verify that the dedicated Pod snapshot bucket exists and that the GKE service
  agent has `roles/storage.objectUser` on it.

  Snapshots are written to the dedicated
  `${ira_online_gpu_pod_snapshots_bucket_name}` bucket by the workload's
  Kubernetes service account, while deleting a `PodSnapshot` is performed by the
  Pod snapshot controller acting as the GKE service agent. Deploying
  `terraform/online_gpu` provisions this bucket with soft delete disabled and
  grants `roles/storage.objectUser` to the GKE service agent automatically.
  Confirm the binding on the snapshot bucket:

  ```shell
  cluster_project_number=$(gcloud projects describe ${cluster_project_id} --format="value(projectNumber)")
  gcloud storage buckets get-iam-policy gs://${ira_online_gpu_pod_snapshots_bucket_name} \
  --format="json" | grep "service-${cluster_project_number}@container-engine-robot.iam.gserviceaccount.com"
  ```

  Without this grant, deleting a `PodSnapshot` does not complete and its data
  stays in the bucket.

> [!NOTE]
>
> On some GKE Standard node images (for example `1.36.4-gke.1247000` and
> `1.36.4-gke.1391000`), gVisor core tagging is enabled on GPU sandbox nodes and
> causes sandboxed Pods to fail during sandbox creation with
> `FailedCreatePodSandBox`
> (`Failed read current core tags: prctl(PR_SCHED_CORE, ...) (errno=3)`). GKE
> Autopilot is not affected. If you run on GKE Standard and observe
> `FailedCreatePodSandBox`, apply the opt-in workaround DaemonSet described in
> [Pods fail with `FailedCreatePodSandBox`](#pods-fail-with-failedcreatepodsandbox).

## Path A: Pod snapshots on NVIDIA L4 or H100

This path loads Llama 3.1 8B directly from the Hugging Face Hub, so no model
download job is required.

- Source the environment configuration.

  ```shell
  source "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/scripts/set_environment_variables.sh"
  ```

- Configure the deployment.

  ```shell
  "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-podsnapshot-fast-restore/configure_vllm_podsnapshot.sh"
  ```

- Select a variant and set the served model name.

  - **Llama 3.1 8B on NVIDIA L4**:

    ```shell
    export VLLM_VARIANT="l4-llama-3-1-8b-instruct"
    export SERVED_MODEL_NAME="meta-llama/Llama-3.1-8B-Instruct"
    ```

  - **Llama 3.1 8B on NVIDIA H100 80GB**:

    ```shell
    export VLLM_VARIANT="h100-llama-3-1-8b-instruct"
    export SERVED_MODEL_NAME="meta-llama/Llama-3.1-8B-Instruct"
    ```

  Ensure that you have enough quota in your project to provision two GPUs of the
  selected type: one for the cold-start replica and one for the replica restored
  from the snapshot. For more information about viewing GPU quotas, see
  [Allocation quotas: GPU quota](https://cloud.google.com/compute/resource-usage#gpu_quota).

- Create the Secret that the workload uses to download the model from the
  Hugging Face Hub.

  ```shell
  kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} create secret generic huggingface-token \
  --from-literal=token="$(gcloud secrets versions access latest \
  --project=${huggingface_secret_manager_project_id} \
  --secret=${huggingface_hub_access_token_read_secret_manager_secret_name})"
  ```

  A native Kubernetes `Secret` volume (`optional: true`) is used instead of a
  Secret Store CSI volume (`secrets-store.csi.k8s.io`) because GKE Pod snapshots
  do not support CSI volumes on checkpointed Pods. Before triggering the
  checkpoint, the startup wrapper deletes the token files and large weight files
  (`*.safetensors`, `*.bin`, `*.pt`, `*.lock`) from `/root/.cache/huggingface`
  so credentials and duplicate weights are not persisted in the snapshot image,
  while keeping small tokenizer and configuration files in the `emptyDir` cache
  in case a restored replica lazily re-reads them.

- Deploy the inference workload.

  ```shell
  kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-podsnapshot-fast-restore/${VLLM_VARIANT}"
  ```

Continue with [Capture the snapshot](#capture-the-snapshot).

## Path B: Pod snapshots and Run:ai Model Streamer

This path streams Gemma 4 31B from Cloud Storage with the Run:ai Model Streamer,
so the weights must be staged in the model bucket first.

### Download the model to Cloud Storage

- Set the model.

  ```shell
  export HF_MODEL_ID="google/gemma-4-31b-it"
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

- Watch the model download job until it is complete.

  ```shell
  watch --color --interval 5 --no-title \
  "kubectl --namespace=${huggingface_hub_downloader_kubernetes_namespace_name} get job/${HF_MODEL_ID_HASH}-hf-model-to-gcs | GREP_COLORS='mt=01;92' egrep --color=always -e '^' -e 'Complete'
  echo '\nLogs(last 10 lines):'
  kubectl --namespace=${huggingface_hub_downloader_kubernetes_namespace_name} logs job/${HF_MODEL_ID_HASH}-hf-model-to-gcs --all-containers --tail 10"
  ```

  When the job is complete, you will see the following:

  ```text
  NAME                       STATUS     COMPLETIONS   DURATION   AGE
  XXXXXXXX-hf-model-to-gcs   Complete   1/1           ###        ###
  ```

  You can press `CTRL`+`c` to terminate the watch. If the job does not start,
  see
  [The model download job stays `Pending`](#the-model-download-job-stays-pending).

- Delete the model download job.

  ```shell
  kubectl delete --ignore-not-found --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/huggingface"
  ```

### Deploy the inference workload

- Configure the deployment.

  ```shell
  "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-podsnapshot-fast-restore/configure_vllm_podsnapshot.sh"
  ```

- Select a variant.

  - **Gemma 4 31B on NVIDIA H100 80GB**:

    ```shell
    export VLLM_VARIANT="h100-gemma-4-31b-it"
    ```

  - **Gemma 4 31B on NVIDIA RTX Pro 6000 96GB**:

    ```shell
    export VLLM_VARIANT="rtx-pro-6000-gemma-4-31b-it"
    ```

  Ensure that you have enough quota in your project to provision two GPUs of the
  selected type: one for the cold-start replica and one for the replica restored
  from the snapshot. When on-demand capacity is not available, the compute class
  falls back to flex-start and Spot VMs, which use preemptible GPU quota. For
  more information about viewing GPU quotas, see
  [Allocation quotas: GPU quota](https://cloud.google.com/compute/resource-usage#gpu_quota).
  The GPU must also be offered in your cluster's region. See
  [GPU locations](https://cloud.google.com/compute/docs/gpus/gpu-regions-zones).

- Set the served model name.

  ```shell
  export SERVED_MODEL_NAME="google/gemma-4-31b-it"
  ```

- Deploy the inference workload.

  ```shell
  kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-podsnapshot-fast-restore/${VLLM_VARIANT}"
  ```

  Path B overlays stream weights from Cloud Storage and do not require the
  `huggingface-token` Secret. Their resource patch requests `memory: 140Gi` (on
  GKE Autopilot, pod memory is billed per requested GiB) and
  `ephemeral-storage: 30Gi` for `torch.compile`, Triton, and FlashInfer caches.

## Capture the snapshot

The deployment includes a `PodSnapshotPolicy` that checkpoints the first healthy
replica and restores every replica scheduled after the snapshot is available. No
command is needed to create the snapshot, but each step is worth observing.

- Watch the cold-start replica until it is ready.

  ```shell
  watch --color --interval 5 --no-title \
  "kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} get deployment/vllm-fast-restore-${VLLM_VARIANT} | GREP_COLORS='mt=01;92' egrep --color=always -e '^' -e '1/1     1            1'"
  ```

  You can press `CTRL`+`c` to terminate the watch.

- Confirm that the workload triggered the checkpoint.

  ```shell
  kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} logs \
  deployment/vllm-fast-restore-${VLLM_VARIANT} | grep -e "Model loading took" -e "\[podsnapshot\]"
  ```

  The output is similar to the following:

  ```text
  [podsnapshot] Waiting for the model server to become healthy...
  (EngineCore pid=103) INFO ... Model loading took 15.0 GiB and 24.218545 seconds
  [podsnapshot] Model server is healthy.
  [podsnapshot] Triggering the cooperative checkpoint...
  [podsnapshot] Checkpoint complete (or pod restored from snapshot).
  ```

- Watch the snapshot until it is ready.

  ```shell
  watch --color --interval 15 --no-title \
  "kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} get podsnapshots \
  --sort-by=.metadata.creationTimestamp \
  --output=custom-columns='NAME:.metadata.name,READY:.status.conditions[?(@.type==\"Ready\")].reason,CHECKPOINT:.status.conditions[?(@.type==\"Checkpoint\")].reason' \
  | GREP_COLORS='mt=01;92' egrep --color=always -e '^' -e 'AllSnapshotsAvailable'"
  ```

  While the snapshot uploads, both columns report `AwaitingCheckpoint`. When the
  snapshot is ready, you will see the following:

  ```text
  NAME                                   READY                   CHECKPOINT
  XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX   AllSnapshotsAvailable   Succeeded
  ```

  You can press `CTRL`+`c` to terminate the watch.

> [!IMPORTANT]
>
> Capturing a snapshot takes minutes. Path A produces a snapshot of about 20 GiB
> in four to five minutes. Path B produces a snapshot of about 68 GiB in about
> 13 minutes. For most of that time only two small snapshot objects are visible
> in the bucket, because the memory image appears when its upload completes. GKE
> pauses the cold-start replica to take the snapshot: it stops answering
> requests within seconds of the trigger and resumes when the memory image
> finishes uploading (about 4 minutes for Path A and 13 minutes for Path B).
> While paused, the readiness probe (`failureThreshold: 3`) marks the Pod not
> ready after about six seconds so the Service stops sending traffic to it until
> the upload completes and the replica resumes. Keep the cold-start replica
> running until the snapshot is ready. If it is deleted or evicted before then,
> the checkpoint fails.

## Measure the restore

A restored replica reports `Ready` within seconds, because vLLM answers
`/health` as soon as gVisor resumes the process. GKE is still
[loading the rest of its memory](https://cloud.google.com/kubernetes-engine/docs/concepts/pod-snapshots#restore-readiness)
from Cloud Storage at that point, and requests sent to the replica wait until
the restore completes. GKE then sets the Pod's `PodRestored` condition. Measure
a restore by when the replica first answers a request, not by when it becomes
`Ready`.

- Record when the cold-start replica was scheduled, when its container started,
  and when it became ready.

  ```shell
  COLD_POD=$(kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} get pods \
  --selector=app=vllm-fast-restore-${VLLM_VARIANT} --output=jsonpath='{.items[0].metadata.name}')

  kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} get pod ${COLD_POD} \
  --output=jsonpath='{range .status.conditions[*]}{.type}{"\t"}{.lastTransitionTime}{"\n"}{end}{"ContainerStarted\t"}{.status.containerStatuses[0].state.running.startedAt}{"\n"}'
  ```

  For the cold-start replica, `Ready` first transitions to `True` when vLLM
  finishes initializing and answers `/health`, which also triggers the
  cooperative checkpoint and pauses the replica until the snapshot upload
  completes.

- Scale out to two replicas and measure the new replica.

  ```shell
  "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-podsnapshot-fast-restore/measure_restore.sh" 2
  ```

  The script scales the deployment, sends a request to each new Pod every half
  second from the existing replica as soon as the new Pod has an IP address, and
  prints one row per new Pod:

  ```text
  POD (suffix)             NODE_AGE IMAGE                READY POD_RESTORED  FIRST_RESPONSE   LATENCY  LOADING
  -31b-it-XXXXXXXXXX-XXXXX    42.0s in 1.675s             5.0s        33.0s           37.9s     28.0s        0
  ```

  - `NODE_AGE` is the node's age when the Pod was scheduled. A value under a
    minute or two means the Pod landed on a new node. A restore onto the node
    that took the snapshot, or onto a node that already has the image, is a few
    seconds faster to `Ready` but not meaningfully faster to serve.
  - `IMAGE` is the image pull event. `already present` means the image was on
    the node's disk. A pull of a few seconds means Image streaming served the
    image. On an Autopilot cluster used while developing this guide, pulls onto
    new nodes took about four minutes until Image streaming had cached the
    image, and that time added directly to the restore.
  - `READY`, `POD_RESTORED`, and `FIRST_RESPONSE` are seconds from
    `PodScheduled`. `LATENCY` is how long the first successful request took,
    which is mostly time spent waiting for the restore to finish.
  - `LOADING` counts model-loading lines in the Pod's logs. It must be `0`. A
    restored replica does no startup work.

  If no free GPU node is available, node auto-provisioning creates one before
  the Pod is scheduled. That time is not part of the restore, but it can be
  longer than the restore and the cold start together. In the validation of this
  guide, a new NVIDIA RTX Pro 6000 or H100 Spot node usually took one to three
  minutes, but H100 Spot capacity in the region was unavailable for about 40
  minutes, and NVIDIA L4 capacity, both on-demand and Spot, for more than an
  hour. GKE Autopilot can shorten node provisioning with
  [fast-starting nodes](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-gpu/vllm-fast-start-reference-architecture.md#fast-starting-nodes),
  but not for Spot VMs or for the A3 High machine types that provide the H100
  GPUs, so the validation of this guide doesn't include them.

  In the validation of this guide on GKE Autopilot (`1.36.4-gke.2046002` in
  `us-central1`, vLLM `v0.26.0`) and GKE Standard (`1.36.4-gke.1391000` in
  `europe-west4`, vLLM `v0.19.1`), the restored replica served its first
  response in 28.2 seconds (`v0.26.0`) and 26 to 29 seconds (`v0.19.1`) after it
  was scheduled for Path A on L4, against 162 to 433 seconds for the cold start,
  and in 41.0 seconds (`v0.26.0`) and 46 to 52 seconds (`v0.19.1`) on H100,
  against 68 to 168 seconds. For Path B it was 53.3 to 56.3 seconds (`v0.26.0`)
  and 36 to 38 seconds (`v0.19.1`) on H100, against 224 to 240 seconds, and
  104.9 seconds (`v0.26.0`, which includes a one-time Triton attention prefill
  JIT compile on the first request) and 35 to 43 seconds (`v0.19.1`) on RTX Pro
  6000, against 210 to 215 seconds. `Ready` came 3 to 41 seconds after
  scheduling in every case, before the first response. Restoring onto a node
  that already had the image, or onto four new nodes at the same time, changed
  the first response by no more than a few seconds. The validation didn't use
  [Rapid Cache](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-gpu/vllm-with-runai-model-streamer.md#optional-cache-the-model-with-rapid-cache),
  which caches the model weights bucket (`*-hf-hub-models`) rather than the
  dedicated Pod snapshots bucket (`*-pod-snapshots`).

- Send a request to the restored replica.

  ```shell
  RESTORED_POD=$(kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} get pods \
  --selector=app=vllm-fast-restore-${VLLM_VARIANT} --output=jsonpath='{.items[*].metadata.name}' \
  | tr ' ' '\n' | grep -v ${COLD_POD} | head -1)

  kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} exec ${RESTORED_POD} -- \
  curl --silent --fail --retry 5 --retry-all-errors --retry-delay 1 http://localhost:8000/v1/chat/completions \
  --header "Content-Type: application/json" \
  --data '{
    "model": "'${SERVED_MODEL_NAME}'",
    "messages": [ { "role": "user", "content": "What is the capital of France? Answer in one sentence." } ],
    "max_tokens": 30
  }' | jq -r '.choices[0].message.content'
  ```

  ```text
  The capital of France is Paris.
  ```

> [!CAUTION]
>
> A snapshot is matched to one pod template. **Any** change to the Deployment's
> pod template, such as a flag, an environment variable, a resource request, or
> the container image, results in a cold start and a new snapshot. Finish tuning
> before you rely on a snapshot.

## Troubleshooting

If you experience any issue while deploying the workload, see the
[Online inference with GPUs Troubleshooting](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-gpu/troubleshooting.md)
guide. The issues below are specific to this guide.

### The model download job stays `Pending`

The model download job selects its node with the
[`model-download` compute class](/platforms/gke/base/core/custom_compute_class/templates/manifests/cpu/custom-compute-model-download.yaml),
which allows only `c4-standard-4-lssd` and `c3-standard-4-lssd` machines. If the
job's Pod events show `GCE quota exceeded`, the project has no CPU quota for
those machine families in the region, or the machine type is not offered there.
Check the events:

```shell
kubectl --namespace=${huggingface_hub_downloader_kubernetes_namespace_name} get events \
--field-selector=reason=FailedScaleUp
```

```text
LAST SEEN   TYPE      REASON          OBJECT                               MESSAGE
###         Warning   FailedScaleUp   pod/XXXXXXXX-hf-model-to-gcs-XXXXX   Node scale up in zones ... associated with this pod failed: GCE quota exceeded. Pod is at risk of not being scheduled.
```

Request C4 CPU quota for the region, or use a region where the project has it.

### Pods fail with `FailedCreatePodSandBox`

If the Pod is scheduled on a GKE Standard cluster but never starts, and its
events show the following, gVisor core tagging is enabled on the node (see
[`google/gvisor#11062`](https://github.com/google/gvisor/issues/11062)):

```text
Failed to create pod sandbox: ... cannot create sandbox: cannot read client sync file: waiting for sandbox to start: EOF
```

On a GKE Standard cluster (GKE Autopilot is not affected and rejects privileged
DaemonSets in `kube-system`), apply the opt-in `node-setup` DaemonSet, which is
scoped to the GPU compute classes used by this guide and disables core tagging
in `/run/containerd/runsc/config.toml` before restarting containerd on matching
sandbox nodes:

```shell
kubectl apply --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-podsnapshot-fast-restore/node-setup"
kubectl --namespace=kube-system get daemonset gvisor-disable-core-tags
```

If it was applied after the node joined, the Pod recovers on its own once
containerd restarts on that node. Note that restarting containerd is disruptive
to any pods already running on that node, so apply the DaemonSet before scaling
up workloads on affected GKE Standard node pools.

### The checkpoint fails with `runsc error: exit status 128`

The most common cause is an NVIDIA driver older than 570. The Pod starts and
serves normally, and only fails when the checkpoint is attempted. Check the
snapshot agent log:

```shell
kubectl --namespace=gke-managed-pod-snapshots logs \
--selector=app=pod-snapshot-agent --container=gps-agent --tail=60
```

```text
failed to load /usr/local/nvidia/bin/gvisor-cuda-cr: no such file or directory
```

GPU checkpointing relies on a helper that is only installed on nodes with driver
570 or newer. Select GPU nodes with a custom compute class, which pins
`driverVersion: latest`, rather than with the `cloud.google.com/gke-accelerator`
label, which is satisfied by the older default driver. The overlays in this
guide already do this.

The same error has also been observed when checkpointing a model served with
`--tensor-parallel-size` greater than 1 on a supported driver. Multi-GPU
snapshots are not supported by this architecture.

The error is also reported when the Pod is evicted before the upload completes.
The GPU compute classes enable active migration, which drains a node to move its
Pods to a more preferred node configuration. Check the events for an eviction:

```shell
kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} get events \
--field-selector=reason=ScaleDown
```

```text
LAST SEEN   TYPE     REASON      OBJECT                                            MESSAGE
###         Normal   ScaleDown   pod/vllm-fast-restore-XXXXXXXX-XXXXXXXXXX-XXXXX   deleting pod for node scale down
```

The deployment includes a `PodDisruptionBudget` with `minAvailable: 1`, which
blocks voluntary disruptions while the single cold-start replica is running,
while still allowing node drains and consolidation when scaled out to two or
more ready replicas. Confirm that it exists:

```shell
kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} get pdb/vllm-fast-restore-${VLLM_VARIANT}
```

```text
NAME                         MIN AVAILABLE   MAX UNAVAILABLE   ALLOWED DISRUPTIONS   AGE
vllm-fast-restore-XXXXXXXX   1               N/A               0                     ###
```

### The checkpoint is never triggered

If a replica that was not restored logs the following, the checkpoint device was
never made available to it:

```text
[podsnapshot] /proc/gvisor/checkpoint is absent; skipping checkpoint trigger.
```

Confirm that the `PodSnapshotPolicy` selector matches the Pod labels, and that
the Deployment does not carry a `podsnapshot.gke.io/restore-from-policy`
annotation. That annotation is not required for restore, and on a cold start it
prevents the first snapshot from being captured.

### The checkpoint appears to hang

The `PodSnapshot` reports `AwaitingCheckpoint` for the whole upload, including
after the workload has triggered the checkpoint. Snapshot objects are written to
the bucket root under the snapshot name. Two small objects, `checkpoint.img` and
`pages_meta.img`, appear within a minute of the trigger. The memory image,
`pages.img`, appears only when its upload completes. List the objects of the
newest snapshot:

```shell
SNAPSHOT=$(kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} get podsnapshots \
--sort-by=.metadata.creationTimestamp --output=jsonpath='{.items[-1].metadata.name}')

gcloud storage ls --long "gs://${ira_online_gpu_pod_snapshots_bucket_name}/${SNAPSHOT}/**"
```

If only the two small objects are listed, the upload is still in progress. Allow
the time given in [Capture the snapshot](#capture-the-snapshot) before you
conclude that it has stalled. If the `CHECKPOINT` column reports `Failed`, see
[The checkpoint fails with `runsc error: exit status 128`](#the-checkpoint-fails-with-runsc-error-exit-status-128).

The cold-start replica is paused during the upload, so its events report
`Readiness probe failed: ... context deadline exceeded`, the Pod transitions to
not ready while paused, and `kubectl exec` into it fails or waits. The replica
resumes and returns to `Ready` when the memory image has been uploaded.

### Deleting a snapshot hangs

If `kubectl delete podsnapshot` prints `deleted` but then times out, and the
`PodSnapshot` remains with a `deletionTimestamp`, the most likely cause is that
the Pod snapshot controller cannot delete the snapshot data. Confirm that the
GKE service agent has the Storage Object User role on the bucket, as described
in
[Verify the cluster for Pod snapshots](#verify-the-cluster-for-pod-snapshots).

## Clean up

- Delete the inference Deployment.

  ```shell
  kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} delete \
  deployment/vllm-fast-restore-${VLLM_VARIANT} --ignore-not-found
  ```

- Delete the snapshots and confirm their storage was removed.

  ```shell
  SNAPSHOTS=$(kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} get podsnapshots \
  --output=jsonpath="{range .items[?(@.spec.policyName=='vllm-fast-restore-snapshot-policy-${VLLM_VARIANT}')]}{.metadata.name}{' '}{end}")

  if [[ -n "${SNAPSHOTS}" ]]; then
    kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} delete podsnapshots ${SNAPSHOTS}
    for snapshot in ${SNAPSHOTS}; do
      gcloud storage ls "gs://${ira_online_gpu_pod_snapshots_bucket_name}/${snapshot}/"
    done
  fi
  ```

  Each listing reports that no objects matched:

  ```text
  ERROR: (gcloud.storage.ls) One or more URLs matched no objects.
  ```

  Delete the snapshots before the policy and storage configuration in the next
  step. Because the dedicated snapshot bucket has soft delete disabled, deleted
  snapshot objects are purged immediately without soft-delete retention billing.

- Delete the rest of the inference workload, including the snapshot policy and
  the variant's cluster-scoped `PodSnapshotStorageConfig`
  (`vllm-fast-restore-snapshot-config-${VLLM_VARIANT}`).

  ```shell
  kubectl delete --ignore-not-found --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-podsnapshot-fast-restore/${VLLM_VARIANT}"
  ```

- If you applied the GKE Standard node-setup DaemonSet, delete it.

  ```shell
  kubectl delete --ignore-not-found --kustomize "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/vllm-podsnapshot-fast-restore/node-setup"
  ```

- If you followed Path A, delete the Hugging Face token Secret.

  ```shell
  kubectl --namespace=${ira_online_gpu_kubernetes_namespace_name} delete secret huggingface-token --ignore-not-found
  ```

- Destroy the online GPU resources.

  ```shell
  export TF_PLUGIN_CACHE_DIR="${ACP_REPO_DIR}/.terraform.d/plugin-cache"
  cd ${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/online_gpu && \
  rm -rf .terraform/ terraform.tfstate* && \
  terraform init && \
  terraform destroy -auto-approve && \
  git restore "${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/inference-ref-arch.auto.tfvars"
  ```
