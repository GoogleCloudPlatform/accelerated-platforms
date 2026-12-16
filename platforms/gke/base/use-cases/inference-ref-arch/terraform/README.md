# GKE Inference reference implementation

## Architecture

![Reference Architecture](/docs/platforms/gke/base/use-cases/inference-ref-arch/images/reference_architecture_simple.svg)

## Before you begin

This guide is a reference implementation of the
[GKE Inference reference architecture](/docs/platforms/gke/base/use-cases/inference-ref-arch/README.md).
Before provisioning the cluster in a specific region, see the
[AI inference proof-of-concept (PoC) and capacity-finding guide](/docs/platforms/gke/base/use-cases/inference-ref-arch/poc-capacity-and-rapid-deployment-guide.md)
to identify regions and zones with the highest accelerator obtainability and
align with your existing data estate.

### Permissions

You can choose between Project Owner access or granular access to implement a
principle of least privilege access.

#### Option 1: Project Owner role

Your account will have full administrative access to the project.

- `roles/owner`: Full access to all resources in the project.
  ([Project Owner role](https://cloud.google.com/iam/docs/roles-overview#legacy-basic))

#### Option 2: Granular Access

Your account needs to be assigned the following roles to access to the required
resources:

- `roles/artifactregistry.admin`: Grants full administrative access to Artifact
  Registry, allowing management of repositories and artifacts.
- `roles/browser`: Provides read-only access to browse resources in a project.
- `roles/compute.networkAdmin`: Grants full control over Compute Engine network
  resources.
- `roles/container.clusterAdmin`: Provides full control over Google Kubernetes
  Engine (GKE) clusters, including creating and managing clusters.
- `roles/iam.serviceAccountAdmin`: Grants full control over managing service
  accounts in the project.
- `roles/resourcemanager.projectIamAdmin`: Allows managing IAM policies and
  roles at the project level.
- `roles/servicenetworking.serviceAgent`: Allows managing service networking
  configurations.
- `roles/serviceusage.serviceUsageAdmin`: Grants permission to enable and manage
  services and APIs for a project.

### Requirements

This guide was designed to be run from
[Cloud Shell](https://cloud.google.com/shell) in the Google Cloud console. Cloud
Shell has the following tools installed:

- [Google Cloud Command Line Interface (`gcloud` CLI)](https://cloud.google.com/cli)
- `curl`
- `envsubst`
- `jq`
- `kubectl`
- `sponge`
- `telnet`
- `wget`

## Prepare the environment

### Pull the source code

- Open [Cloud Shell](https://cloud.google.com/shell).

- Clone the repository and set the repository directory environment variable.

  ```
  git clone https://github.com/GoogleCloudPlatform/accelerated-platforms && \
  cd accelerated-platforms && \
  export ACP_REPO_DIR="$(pwd)"
  ```

  To set the `ACP_REPO_DIR` value for new shell instances, write the value to
  your shell initialization file.

  `bash`

  ```shell
  sed -n -i -e '/^export ACP_REPO_DIR=/!p' -i -e '$aexport ACP_REPO_DIR="'"${ACP_REPO_DIR}"'"' ${HOME}/.bashrc
  ```

  `zsh`

  ```shell
  sed -n -i -e '/^export ACP_REPO_DIR=/!p' -i -e '$aexport ACP_REPO_DIR="'"${ACP_REPO_DIR}"'"' ${HOME}/.zshrc
  ```

### Configuration

Terraform loads variables in the following order, with later sources taking
precedence over earlier ones:

- Environment variables (`TF_VAR_<variable_name>`)
- Any `*.auto.tfvars` or files, processed in lexical order of their filenames.
- Any `-var` and `-var-file` options on the command line, in the order they are
  provided.

For more information about providing values for Terraform input variables, see
[Terraform input variables](https://developer.hashicorp.com/terraform/language/values/variables).

- Set the platform default project ID

  ```shell
  export TF_VAR_platform_default_project_id="<PROJECT_ID>"
  ```

  **-- OR --**

  ```shell
  vi ${ACP_REPO_DIR}/platforms/gke/base/_shared_config/platform.auto.tfvars
  ```

  ```hcl
  platform_default_project_id = "<PROJECT_ID>"
  ```

### Install Terraform 1.8.0+

> [!IMPORTANT]  
> At the time this guide was written, Cloud Shell had Terraform v1.5.7 installed
> by default. Terraform version 1.8.0 or later is required for this guide.

- Run the `install_terraform.sh` script to install Terraform 1.8.0.

  ```shell
  "${ACP_REPO_DIR}/tools/bin/install_terraform.sh"
  ```

## Deploy and configure Google Cloud resources

- Deploy the inference reference implementation.

  **GKE Autopilot**

  ```shell
  ${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/deploy-ap.sh
  ```

  > The `deploy-ap.sh` script usually takes 15 to 20 minutes.

  **GKE Standard**

  ```shell
  ${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/deploy-standard.sh
  ```

  > The `deploy-standard.sh` script usually takes 15 to 20 minutes.

- Configure the platform.

  - \[Optional\]
    [Hugging Face initialization](/platforms/gke/base/core/huggingface/initialize/README.md)
  - \[Optional\]
    [NVIDIA NGC initialization](/platforms/gke/base/core/nvidia/initialize/README.md)

### Resources created

- Cloud Storage Buckets

  - Hugging Face Hub models
  - Terraform state

- VPC Network

  - Cloud Router
    - Google API direct connectivity routes
  - Regional Subnet
    - NAT Gateway
  - VPC firewall rules
    - Allow Google API direct connectivity rule

- Private GKE Cluster

  - Automatic application monitoring
  - Custom Compute Classes

    - <details>
        <summary>        
          <a href="/platforms/gke/base/core/custom_compute_class/templates/manifests/cpu">CPU</a>
        </summary>
        <ul>
          <li>cpu-e2-s-16</li>
          <li>cpu-n4-8</li>
          <li>cpu-n4-s-8</li>
        <ul>
      </details>
    - <details>
        <summary>        
          <a href="/platforms/gke/base/core/custom_compute_class/templates/manifests/gpu">GPU</a>
        </summary>
        <ul>
          <li>gpu-a100-40gb-x2</li>
          <li>gpu-a100-80gb-x1</li>
          <li>gpu-h100-80gb-high-x1</li>
          <li>gpu-h100-80gb-high-x2</li>
          <li>gpu-h100-80gb-high-x4</li>
          <li>gpu-h100-80gb-high-x8</li>
          <li>gpu-h100-80gb-mega-x8</li>
          <li>gpu-h200-141gb-ultra-x8</li>
          <li>gpu-l4-24gb-s4-x1</li>
          <li>gpu-l4-24gb-s8-x1</li>
          <li>gpu-l4-24gb-s12-x1</li>
          <li>gpu-l4-24gb-s16-x1</li>
          <li>gpu-l4-24gb-s32-x1</li>
          <li>gpu-l4-24gb-x2</li>
          <li>gpu-l4-24gb-x4</li>
          <li>gpu-l4-24gb-x8</li>
          <li>gpu-rtx-pro-6000-96gb-x1</li>
          <li>gpu-rtx-pro-6000-96gb-x1-2</li>
          <li>gpu-rtx-pro-6000-96gb-x1-4</li>
          <li>gpu-rtx-pro-6000-96gb-x1-8</li>
        <ul>
      </details>
    - <details>
        <summary>
          <a href="/platforms/gke/base/core/custom_compute_class/templates/manifests/tpu">TPU</a>
        </summary>
        <ul>
          <li>tpu-v4-2x2x1</li>
          <li>tpu-v4-2x2x2</li>
          <li>tpu-v5e-2x2</li>
          <li>tpu-v5e-2x4</li>
          <li>tpu-v5p-2x2x1</li>
          <li>tpu-v5p-2x2x2</li>
          <li>tpu-v6e-2x2</li>
          <li>tpu-v6e-2x4</li>
        </ul>
      </details>

  - Gateway API
    - Inference Gateway
  - `system` Node Pool (GKE Standard only)
  - Workloads
    - Custom metrics adapter
    - Jobset
    - Kueue
    - LeaderWorkerSet (LWS)
    - [Priority Classes](/platforms/gke/base/core/workloads/priority_class/templates/manifests)
      - [critical](/platforms/gke/base/core/workloads/priority_class/templates/manifests/priority-class-critical.yaml)
      - [high](/platforms/gke/base/core/workloads/priority_class/templates/manifests/priority-class-high.yaml)
      - [standard](/platforms/gke/base/core/workloads/priority_class/templates/manifests/priority-class-standard.yaml)
        (default)
      - [low](/platforms/gke/base/core/workloads/priority_class/templates/manifests/priority-class-low.yaml)
      - [lowest](/platforms/gke/base/core/workloads/priority_class/templates/manifests/priority-class-lowest.yaml)

- Secret Manager Secrets

  - Hugging Face Hub read token
  - Hugging Face Hub write token

## Example

This reference implementation is designed to support various inference patterns.
Some example patterns provided are:

- [Online inference with GPUs](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-gpu/README.md)
  - [Multi-region GKE inference foundation](/docs/platforms/gke/base/use-cases/inference-ref-arch/multi-region-gke-inference-foundation.md)
  - [NVIDIA TensorRT-LLM and Nemotron-3 reference architecture on multi-region GKE](/docs/platforms/gke/base/use-cases/inference-ref-arch/trtllm-nemotron3-reference-architecture.md)
  - [15-minute Presenter Beat Sheet: Global open-model inference with TensorRT-LLM, NVIDIA Nemotron-3, and GKE Pod snapshots on RTX PRO 6000](/docs/platforms/gke/base/use-cases/inference-ref-arch/trtllm-poc-15min-demo-runbook.md)
  - [NVIDIA Dynamo and TensorRT-LLM reference architecture on multi-region GKE](/docs/platforms/gke/base/use-cases/inference-ref-arch/dynamo-trtllm-reference-architecture.md)
  - [15-minute Presenter Beat Sheet: Multi-region NVIDIA Dynamo KV routing, host KV cache offloading, disaggregated P/D, and cross-region failover on GKE](/docs/platforms/gke/base/use-cases/inference-ref-arch/dynamo-trtllm-poc-15min-demo-runbook.md)
  - [Fast-start inference reference architecture](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-gpu/vllm-fast-start-reference-architecture.md)
  - [GKE Pod snapshots inference reference architecture](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-gpu/vllm-podsnapshots-reference-architecture.md)
  - [Online inference using Diffusers with GPUs on Google Kubernetes Engine (GKE)](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-gpu/diffusers-with-hf-model.md)
  - [Online inference using vLLM with GKE Pod snapshots and GPUs on Google Kubernetes Engine (GKE)](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-gpu/vllm-with-podsnapshots.md)
  - [Online inference using vLLM with GPUs on Google Kubernetes Engine (GKE)](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-gpu/vllm-with-hf-model.md)
  - [Online inference using vLLM with NVIDIA Run:ai Model Streamer and GPUs on Google Kubernetes Engine (GKE)](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-gpu/vllm-with-runai-model-streamer.md)
- [Online inference with TPUs](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-tpu/README.md)
  - [Online inference using MaxDiffusion with TPUs on Google Kubernetes Engine (GKE)](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-tpu/max-diffusion-with-hf-model.md)
  - [Online inference using vLLM with TPUs on Google Kubernetes Engine (GKE)](/docs/platforms/gke/base/use-cases/inference-ref-arch/online-inference-tpu/vllm-with-hf-model.md)
- [Tiered LLM serving with TorchTPU v6e, GPU fallback, llm-d, and gVisor Agent Substrate on Google Kubernetes Engine (GKE)](/docs/platforms/gke/base/use-cases/inference-ref-arch/tiered-llm-serving/README.md)

## Clean up

- Teardown the inference reference implementation.

  **GKE Autopilot**

  ```shell
  ${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/teardown-ap.sh
  ```

  > The `teardown-ap.sh` script usually takes 10 to 15 minutes.

  **GKE Standard**

  ```shell
  ${ACP_REPO_DIR}/platforms/gke/base/use-cases/inference-ref-arch/terraform/teardown-standard.sh
  ```

  > The `teardown-standard.sh` script usually takes 10 to 15 minutes.
