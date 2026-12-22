# Ray Grafana dashboards

The JSON files in this directory are the Grafana dashboards that Ray generates,
committed pretty-printed (two-space indent) so that changes are reviewable. They
must be regenerated when the Ray version of the platform changes. The Ray
version that produced them is recorded in each file as a `rayVersion:<VERSION>`
tag.

## Regenerate the dashboards

1. Install the Ray version that the platform deploys:

   ```shell
   python3 -m venv /tmp/ray-dashboards
   /tmp/ray-dashboards/bin/pip install "ray[default]==<RAY_VERSION>"
   ```

2. From this directory, generate the dashboards:

   ```shell
   /tmp/ray-dashboards/bin/python - <<'EOF'
   import json
   from ray.dashboard.modules.metrics import grafana_dashboard_factory as factory

   for name in [
       "default",
       "data",
       "data_llm",
       "serve",
       "serve_deployment",
       "serve_llm",
       "serve_llm_sglang",
       "train",
   ]:
       content, _ = getattr(factory, f"generate_{name}_grafana_dashboard")()
       with open(f"{name}_grafana_dashboard.json", "w", encoding="utf-8") as f:
           f.write(json.dumps(json.loads(content), indent=2) + "\n")
   EOF
   ```

3. Reapply the local patch described in the next section.

## Local patch: Node Count panel (panel `24`)

`default_grafana_dashboard.json` differs from the Ray output in one place: the
`targets` of the **Node Count** panel (`id: 24`).

Ray generates queries on the `autoscaler_active_nodes`,
`autoscaler_recently_failed_nodes`, and `autoscaler_pending_nodes` metrics only.
Ray clusters that use Autoscaler v2 (the KubeRay in-tree autoscaler) report node
counts as `ray_cluster_active_nodes`, `ray_cluster_failed_nodes`, and
`ray_cluster_pending_nodes`, which the generated queries don't cover.

The patch queries the Autoscaler v2 metric first and falls back to the original
metric, for example:

```text
sum(ray_cluster_active_nodes{SessionName=~"$SessionName"}) by (node_type)
  or
sum(autoscaler_active_nodes{SessionName=~"$SessionName",ray_io_cluster=~"$Cluster"}) by (NodeType)
```

The legend uses `{{node_type}}{{NodeType}}` so that it renders for either
metric. After you regenerate the dashboards, copy the three `targets` of panel
`24` from the previous version of the file.
