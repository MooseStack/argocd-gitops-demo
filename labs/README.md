# Feature labs

Each YAML file contains one lab's resources. The renderer substitutes your repository URL, revision, namespace, and platform settings. Edit these source files for durable changes.

The installer applies [core.yaml](core.yaml) first. It creates shared namespaces, projects, and access rules. The other labs are optional, except Promoter builds on Hydrator.

| Walkthrough step | Source | What to observe |
| --- | --- | --- |
| 1 | [applicationsets.yaml](applicationsets.yaml) | Tenant ApplicationSet rolls out dev → stage → prod |
| 2 | [tracking.yaml](tracking.yaml) | Tracking annotations identify the resource that belongs to an app |
| 3 | [notifications.yaml](notifications.yaml) | Tenant-owned notification sends a webhook to a local receiver |
| 4 | [image-updater.yaml](image-updater.yaml) | A newer registry tag updates the running app |
| 5 | [helm.yaml](helm.yaml) | Multiple values files selected through a glob |
| 6 | [impersonation.yaml](impersonation.yaml) | Tenant RBAC allows a ConfigMap and denies a ServiceAccount |
| 7 | [integrity.yaml](integrity.yaml) | An unsigned commit fails; a trusted signed commit succeeds |
| 8 | [hydrator.yaml](hydrator.yaml) | Helm output is committed to preview branches |
| 9 | [promoter.yaml](promoter.yaml) | Health gates promotion; production waits for review |

From the repository root, after installation:

```bash
oc apply --dry-run=server -f rendered/tracking.yaml
oc apply -f rendered/tracking.yaml
```

The lab name is the filename without `.yaml`. This applies `rendered/tracking.yaml`, generated from [tracking.yaml](tracking.yaml). Review the generated file before applying it. For a custom output directory, use that path in `oc apply -f` and pass it as `--output DIR` to render and validate. On upstream Kubernetes, use `kubectl` in place of `oc`.

For shorter presenter commands, use `bash scripts/demo.sh list`, `bash scripts/demo.sh apply tracking`, or `bash scripts/demo.sh status`. The helper chooses the platform CLI and runs a server dry-run before applying. Use `check tracking` for validation alone; all commands accept `--output DIR`.

[Back to the demo](../README.md) · [Full walkthrough and prerequisites](../docs/walkthrough.md)
