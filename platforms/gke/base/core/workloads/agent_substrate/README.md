# Agent Substrate core workload

This terraservice deploys
[Agent Substrate](https://github.com/agent-substrate/substrate) on a GKE cluster
created by the core platform, using only Terraform and `kubectl`. It does not
use the upstream `ate-setup` tool.

It creates a Cloud SQL for PostgreSQL instance on a private IP address, a Cloud
Storage bucket for snapshots, the Google service accounts and IAM bindings, the
certificate authorities, and the Agent Substrate control plane and node
components.

## Requirements

This workload is opt-in. It is not applied by `core/deploy-standard.sh` or
`core/deploy-ap.sh`, apply the `workloads/agent_substrate` terraservice
explicitly.

- **GKE Standard only.** `atelet` runs as a DaemonSet that mounts host paths,
  which GKE Autopilot does not allow.
- The cluster must enable the Kubernetes beta APIs that the pod certificate
  controller uses:

  ```shell
  export TF_VAR_cluster_enable_k8s_beta_apis='["certificates.k8s.io/v1beta1/clustertrustbundles","certificates.k8s.io/v1beta1/podcertificaterequests"]'
  ```

- The networking terraservice must reserve the private services access range
  that Cloud SQL uses. Set this before applying `networking`:

  ```shell
  export TF_VAR_network_cluster_private_services_access_cloudsql_enabled="true"
  ```

- At least one bootstrap owner must be set, see
  [Bootstrap owners](#bootstrap-owners).

## Configuration

The variables are defined in
[`_shared_config/workloads_variables.tf`](/platforms/gke/base/_shared_config/workloads_variables.tf)
with the `ate_` prefix.

### Bootstrap owners

`ate-api-server` does not start without a bootstrap owner, so
`ate_authz_bootstrap_owners` has no usable default and the plan fails when it is
empty. Bootstrap owners are always global owners of the install.

```shell
export TF_VAR_ate_authz_bootstrap_owners='["alice@example.com"]'
```

For development, the shared client ServiceAccount can be used:

```shell
export TF_VAR_ate_authz_bootstrap_owners='["system:serviceaccount:ate-system:ate-client"]'
```

Do not keep `ate-client` as a bootstrap owner outside development. Anyone who
can mint a token for that ServiceAccount is a global owner. See the upstream
[authorization guide](https://github.com/agent-substrate/substrate/blob/v1.0.1/docs/guides/authorization.md).

### Ingress to actors

`ate_ingress_allowed_spiffe_ids` lists the SPIFFE IDs that are allowed to
connect to actors through `atenet-router`. It is empty by default, and the
router then serves no ingress traffic.

```shell
export TF_VAR_ate_ingress_allowed_spiffe_ids='["spiffe://cluster.local/ns/my-namespace/sa/my-client"]'
```

### Snapshot storage access

Snapshot transfers run on tokens scoped to a single actor. `ate-api-server`
mints them by impersonating a dedicated snapshot transfer Google service account
(`ate_transfer_service_account_name`). `atelet` has no IAM access to the
snapshot bucket.

### Actor image pulls

The nodes pull the Agent Substrate images. `atelet` pulls actor images, and it
does so as its own Workload Identity principal, not as the node service account:
the kubelet credential provider plugin runs inside the `atelet` pod.

`atelet` has no Artifact Registry access by default. List the Artifact Registry
repositories that host your actor images in `ate_actor_image_repositories`, and
`atelet` is granted `roles/artifactregistry.reader` on each of them. The role is
never granted on the project. `project_id` defaults to the cluster project.

```shell
export TF_VAR_ate_actor_image_repositories='[{"location":"us-central1","repository":"my-actor-images"}]'
```

Public images and registries outside Artifact Registry need no grant.

## Known limitations

- **Coexistence with the security demo.** This workload and
  [`use-cases/agent-substrate-security-demo`](/platforms/gke/base/use-cases/agent-substrate-security-demo/README.md)
  both own the `ate-system` namespace and the `*.ate.dev` CRDs. Do not deploy
  both on the same cluster.
- **Private services access.** A VPC network has a single
  `servicenetworking.googleapis.com` connection. It is managed by the
  [`networking`](/platforms/gke/base/core/networking/private_services_access.tf)
  terraservice, which adds a reserved range for each workload that enables one,
  so this workload can share a cluster with the
  [`lustre`](/platforms/gke/base/core/workloads/lustre/README.md) workload.
  Destroy this workload before the `networking` terraservice.
- **Namespaces and CRDs are kept on destroy.** They are updated in place so that
  a change does not delete live custom resources, and are therefore not removed
  when the terraservice is destroyed.
- **PostgreSQL administrator password.** The `postgres-role-init` init container
  creates the database roles with the `postgres` user. Its password is generated
  by Terraform, and is stored in the Terraform state and in the
  `ate-api-server-postgres-init` Secret.
