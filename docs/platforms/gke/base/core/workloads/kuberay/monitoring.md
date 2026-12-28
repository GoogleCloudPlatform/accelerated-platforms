# Monitoring KubeRay with Managed Service for Prometheus and Grafana

The core KubeRay workload (`platforms/gke/base/core/workloads/kuberay/`)
configures cluster-wide Ray metrics collection with **Google Cloud Managed
Service for Prometheus (GMP)** and deploys an in-cluster **Grafana** instance
with pre-provisioned Ray dashboards and Ray Dashboard iframe embedding support.

## Architecture

1. **Metric Collection (`ClusterPodMonitoring` & `PodMonitoring`)**:
   - When the GKE Ray Operator add-on is enabled
     (`cluster_addons_ray_operator_enabled = true`, the default), GKE's managed
     `ClusterPodMonitoring` (`ray-monitoring`) automatically scrapes Ray head
     and worker pods on port `metrics` (`8080`, 30s interval). To prevent
     duplicate time series, `core/workloads/kuberay` skips creating its own
     `ClusterPodMonitoring` and `PodMonitoring` resources in this mode.
   - When using the self-managed KubeRay operator
     (`cluster_addons_ray_operator_enabled = false`), `core/workloads/kuberay`
     deploys a cluster-scoped `ClusterPodMonitoring` (`ray`) scraping port
     `metrics` (`8080`, `/metrics`, 30s interval) on all Ray pods matching
     `ray.io/is-ray-node: "yes"`, plus a namespace-scoped `PodMonitoring`
     (`kuberay-operator`) in `kuberay_kubernetes_namespace` (default:
     `kuberay-operator`).
2. **GMP Query Frontend Proxy (`kuberay-gmp-frontend`)**:
   - Runs `gke.gcr.io/prometheus-engine/frontend` in
     `kuberay_kubernetes_namespace`, authenticated via Workload Identity
     Federation for GKE with `roles/monitoring.viewer` on the cluster project.
   - Exposes a standard Prometheus HTTP API at
     `http://kuberay-gmp-frontend.<KUBERAY_NAMESPACE>.svc.cluster.local:9090`
     for both Grafana and the Ray Dashboard (`RAY_PROMETHEUS_HOST`).
3. **In-Cluster Grafana (`kuberay-grafana`)**:
   - Pre-configured with the GMP query frontend as its default `Prometheus`
     datasource and all 8 official Ray dashboards (`rayDefaultDashboard`,
     `rayDataDashboard`, `rayDataLlmDashboard`, `rayServeDashboard`,
     `rayServeDeploymentDashboard`, `rayServeLlmDashboard`,
     `rayServeLlmSglangDashboard`, and `rayTrainDashboard`).
   - Configured with `allow_embedding = true` and anonymous read-only viewer
     access so panels render directly inside the Ray Dashboard UI.

## Prerequisites

- The [GKE Base Platform](/docs/platforms/gke/base/README.md) (or
  [Training reference implementation](/platforms/gke/base/use-cases/training-ref-arch/terraform/README.md))
  is initialized and deployed.
- Google Cloud Managed Service for Prometheus enabled on the GKE cluster
  (enabled by default on GKE Autopilot and in ACP Standard clusters).
- Workload Identity Federation for GKE enabled on the cluster.
- `kuberay_monitoring_enabled = true` (the default).

## Deploy the KubeRay monitoring stack

### Option 1: Deploy with the Training reference architecture (full stack)

To deploy the GKE Standard cluster, `core/workloads/kuberay` (GMP frontend proxy
and Grafana), and the `model_fine_tuning` RayCluster with IAP Gateway routing
for `/grafana`:

1. From the repository root, set the required environment variables:

   ```shell
   export ACP_REPO_DIR="$(pwd)"
   export TF_PLUGIN_CACHE_DIR="${ACP_REPO_DIR}/.terraform.d/plugin-cache"
   mkdir -p "${TF_PLUGIN_CACHE_DIR}"
   export TF_VAR_platform_default_project_id="<YOUR_PROJECT_ID>"
   export TF_VAR_platform_default_region="us-central1"
   export TF_VAR_platform_name="<YOUR_PLATFORM_NAME>"
   export TF_VAR_mft_iap_domain="<YOUR_IAP_DOMAIN>"
   ```

2. Deploy the core platform and training base (includes
   `workloads/auto_monitoring` and `workloads/kuberay`):

   ```shell
   "${ACP_REPO_DIR}/platforms/gke/base/use-cases/training-ref-arch/terraform/deploy-standard.sh"
   ```

3. Apply the `model_fine_tuning` Terraservice (deploys the RayCluster and
   exposes the Ray Dashboard and `/grafana` through the IAP Gateway):

   ```shell
   cd "${ACP_REPO_DIR}/platforms/gke/base/use-cases/training-ref-arch/terraform/model_fine_tuning" && \
   rm -rf .terraform/ terraform.tfstate* && \
   terraform init && \
   terraform plan -input=false -out=tfplan && \
   terraform apply -input=false tfplan && \
   rm tfplan
   ```

> [!IMPORTANT]  
> With `kuberay_monitoring_enabled = true`, the `model_fine_tuning` Terraservice
> applies Gateway resources for Grafana into the `kuberay_kubernetes_namespace`
> namespace, so that namespace and the `kuberay-grafana` Service must already
> exist. On an existing deployment created before KubeRay monitoring was added,
> re-run `deploy-standard.sh` (step 2) before you re-apply `model_fine_tuning`.

### Option 2: Deploy `core/workloads/kuberay` on an existing ACP GKE cluster

If you already have an ACP GKE Standard or Autopilot cluster deployed, apply the
`core/workloads/kuberay` Terraservice directly:

```shell
export TF_PLUGIN_CACHE_DIR="${ACP_REPO_DIR}/.terraform.d/plugin-cache"
cd "${ACP_REPO_DIR}/platforms/gke/base/core/workloads/kuberay" && \
rm -rf .terraform/ terraform.tfstate* && \
terraform init && \
terraform plan -input=false -out=tfplan && \
terraform apply -input=false tfplan && \
rm tfplan
```

> [!NOTE]  
> All namespaced monitoring manifests use `namespace: replaced-by-kustomize` and
> receive their target namespace via Kustomize in
> `monitoring-kustomization.tftpl.yaml`, while `ClusterPodMonitoring` remains
> cluster-scoped.

## Configuration Variables

Shared workload variables in
`platforms/gke/base/_shared_config/workloads_variables.tf`:

| Variable                       | Default            | Description                                                                               |
| ------------------------------ | ------------------ | ----------------------------------------------------------------------------------------- |
| `kuberay_kubernetes_namespace` | `kuberay-operator` | Namespace where the KubeRay operator, GMP query frontend proxy, and Grafana are deployed. |
| `kuberay_monitoring_enabled`   | `true`             | Enables GMP scraping, GMP query frontend proxy, and in-cluster Grafana.                   |
| `kuberay_gmp_frontend_version` | `0.19.4-gke.0`     | Pinned tag for `gke.gcr.io/prometheus-engine/frontend`.                                   |
| `kuberay_grafana_version`      | `13.4.0`           | Pinned tag for `grafana/grafana`.                                                         |

## Configuring a RayCluster to Embed Grafana Panels

KubeRay exports Ray metrics on port `8080` by default. Set the following
environment variables on the Ray head container (already wired in
`platforms/gke/base/use-cases/training-ref-arch/terraform/model_fine_tuning/`):

```yaml
containerEnv:
  - name: RAY_PROMETHEUS_HOST
    value: "http://kuberay-gmp-frontend.<KUBERAY_NAMESPACE>.svc.cluster.local:9090"
  - name: RAY_PROMETHEUS_NAME
    value: "Prometheus"
  - name: RAY_GRAFANA_HOST
    value: "http://kuberay-grafana.<KUBERAY_NAMESPACE>.svc.cluster.local:80/grafana"
  - name: RAY_GRAFANA_IFRAME_HOST
    value: "https://<RAY_DASHBOARD_HOSTNAME>/grafana"
  - name: RAY_GRAFANA_ORG_ID
    value: "1"
```

> [!NOTE]  
> `RAY_GRAFANA_IFRAME_HOST` must be reachable from your browser. In
> `training-ref-arch/terraform/model_fine_tuning`, Grafana is exposed at
> `/grafana` on the same IAP Gateway hostname as the Ray Dashboard (sharing the
> same IAP session cookie with no port-forwarding required). For local
> `kubectl port-forward` access, use `http://localhost:3000/grafana`.

## Accessing Grafana and the Ray Dashboard

1. Forward Grafana locally on port `3000` (replace `<KUBERAY_NAMESPACE>` with
   `kuberay_kubernetes_namespace`, default `kuberay-operator`):

   ```shell
   kubectl -n <KUBERAY_NAMESPACE> port-forward svc/kuberay-grafana 3000:80
   ```

2. In a second terminal, forward your Ray head dashboard locally on port `8265`
   (replace `<RAY_NAMESPACE>` and `<RAY_HEAD_SVC>` with your Ray cluster's
   namespace and head service):

   ```shell
   kubectl -n <RAY_NAMESPACE> port-forward svc/<RAY_HEAD_SVC> 8265:8265
   ```

3. Open `http://localhost:3000/grafana` for standalone Grafana dashboards (**Ray
   Default Dashboard** and **Ray Data Dashboard**) or `http://localhost:8265` to
   view the Ray Dashboard with embedded Grafana panels in the **Metrics** tab.

## Dashboard Screenshots

### Ray Dashboard Overview (Embedded Grafana Panels)

![Ray Dashboard Overview with embedded Grafana Cluster Utilization and Node Count panels](images/ray-dashboard-overview.png)

### Ray Dashboard Metrics — Core

![Ray Dashboard Metrics Core tab showing embedded Grafana Default Dashboard panels](images/ray-dashboard-metrics-core.png)

### Ray Dashboard Metrics — Ray Data

![Ray Dashboard Metrics Ray Data tab showing embedded Grafana Data Dashboard panels](images/ray-dashboard-metrics-data.png)

### Grafana — Default Dashboard (Overview and Health)

![Grafana Default Dashboard Overview and Health showing Node Count and Cluster Utilization](images/grafana-default-overview.png)

### Grafana — Default Dashboard (Hardware Utilization by Node)

![Grafana Default Dashboard Hardware Utilization by Node showing CPU and Memory usage](images/grafana-default-hardware.jpg)

### Grafana — Serve Deployment Dashboard

![Grafana Serve Deployment Dashboard showing Replicas, QPS, and P50/P90/P99 latency per replica](images/grafana-serve-deployment.png)

## Verifying Metrics in Cloud Monitoring

Because metrics are scraped by GMP, they are also available directly in Google
Cloud Console under **Monitoring > Metrics Explorer** using PromQL queries such
as:

- `ray_node_cpu_utilization`
- `ray_node_mem_used`
- `ray_node_gpus_utilization`
- `ray_object_store_memory`
- `ray_tasks`
- `ray_data_output_bytes`

## Clean up

- If deployed via the Training reference architecture, destroy
  `model_fine_tuning` first and then run `teardown-standard.sh`:

  ```shell
  cd "${ACP_REPO_DIR}/platforms/gke/base/use-cases/training-ref-arch/terraform/model_fine_tuning" && \
  terraform destroy -auto-approve
  "${ACP_REPO_DIR}/platforms/gke/base/use-cases/training-ref-arch/terraform/teardown-standard.sh"
  ```

- If deployed standalone on an existing cluster, destroy
  `core/workloads/kuberay`:

  ```shell
  cd "${ACP_REPO_DIR}/platforms/gke/base/core/workloads/kuberay" && \
  terraform destroy -auto-approve
  ```

## References

- [KubeRay Prometheus and Grafana Documentation](https://docs.ray.io/en/latest/kuberay/ecosystem/prometheus-grafana.html#kuberay-prometheus-grafana)
- [Ray Cluster Metrics Documentation](https://docs.ray.io/en/latest/cluster/metrics.html)
- [Google Cloud Managed Service for Prometheus — Query with Grafana](https://cloud.google.com/stackdriver/docs/managed-prometheus/query)
