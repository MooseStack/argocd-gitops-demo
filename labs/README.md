# Feature labs

Each YAML file contains one lab's resources. The renderer substitutes your repository URL, revision, namespace, and platform settings. Edit these source files for durable changes.

A **lab** is one feature demonstration. The [prerequisite setup manifest](core.yaml) creates namespaces and permissions; apply it once with `bash scripts/demo.sh run prereqs` before running labs. Edit the source files here for durable changes, then re-render and apply them.

Each lab has dedicated workload namespaces, listed in the [walkthrough namespace table](../docs/3-walkthrough.md#lab-walkthrough). Argo CD and tenant control resources remain shared; Hydrator and Promoter share their promotion environments.

Use the [walkthrough](../docs/3-walkthrough.md) for starter demonstrations and the experiments below. Promoter requires Hydrator.

| Walkthrough step | Source | What to observe |
| --- | --- | --- |
| 1 | [applicationsets.yaml](applicationsets.yaml) | Tenant ApplicationSet rolls out dev → stage → prod |
| 2 | [tracking.yaml](tracking.yaml) | Tracking annotations identify the resource that belongs to an app |
| 3 | [notifications.yaml](notifications.yaml) | Tenant-owned notification sends a webhook to an in-cluster receiver |
| 4 | [image-updater.yaml](image-updater.yaml) | A changed latest digest updates the running app |
| 5 | [helm.yaml](helm.yaml) | Dev values selected through a glob |
| 6 | [impersonation.yaml](impersonation.yaml) | Tenant RBAC allows a ConfigMap and denies a ServiceAccount |
| 7 | [integrity.yaml](integrity.yaml) | An unsigned commit fails; a trusted signed commit succeeds |
| 8 | [hydrator.yaml](hydrator.yaml) | Helm output is committed to preview branches |
| 9 | [promoter.yaml](promoter.yaml) | Health gates promotion; production waits for review |
| 10a | [rollout-canary.yaml](rollout-canary.yaml) | Canary steps, approval pauses, and HTTP analysis |
| 10b | [rollout-bluegreen.yaml](rollout-bluegreen.yaml) | Preview analysis and manual active Service switching |

[Commands and configuration](../scripts/README.md) · [Back to the demo](../README.md)
