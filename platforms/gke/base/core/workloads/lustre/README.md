# Managed Lustre core workload

This terraservice prepares the cluster project and VPC network for
[Managed Lustre](https://cloud.google.com/managed-lustre/docs/overview): it
enables the Lustre API and creates the firewall rule that allows Lustre traffic
from the reserved private services access range.

## Requirements

Managed Lustre is reached through private services access. A VPC network has a
single `servicenetworking.googleapis.com` connection, so the connection and the
reserved ranges are managed by the
[`networking`](/platforms/gke/base/core/networking/private_services_access.tf)
terraservice and shared with other workloads.

Set this before applying `networking`, then apply `workloads/lustre`:

```shell
export TF_VAR_network_cluster_private_services_access_lustre_enabled="true"
```

Destroy this workload, and any Lustre instance, before the `networking`
terraservice.

## Migrating an existing deployment

Earlier versions of this terraservice created the reserved range and the
connection themselves. They are now removed from this terraservice's state
without being destroyed, and have to be imported in the `networking`
terraservice. Until they are imported, applying `networking` with the variable
set fails because the range already exists; nothing is deleted.

1. Set the variable and regenerate the shared configuration:

   ```shell
   export TF_VAR_network_cluster_private_services_access_lustre_enabled="true"
   cd ${ACP_PLATFORM_CORE_DIR}/initialize && terraform init && terraform apply
   ```

1. Apply this terraservice to remove the range and the connection from its
   state:

   ```shell
   cd ${ACP_PLATFORM_CORE_DIR}/workloads/lustre && terraform init && terraform apply
   ```

1. Import both in the `networking` terraservice, then apply it. Replace the
   project ID, the network name, and the range name
   (`<resource_name_prefix>-<platform_name>-lustre-ip-range`) with your values:

   ```shell
   cd ${ACP_PLATFORM_CORE_DIR}/networking && terraform init
   terraform import 'google_compute_global_address.private_services_access["lustre"]' \
     "projects/<PROJECT_ID>/global/addresses/<RANGE_NAME>"
   terraform import 'google_service_networking_connection.private_services_access["managed"]' \
     "projects/<PROJECT_ID>/global/networks/<NETWORK_NAME>:servicenetworking.googleapis.com"
   terraform apply
   ```
