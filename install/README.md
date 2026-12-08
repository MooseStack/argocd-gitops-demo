# Installation files

Follow the [installation guide](../docs/2-install.md) in order. Run commands from the repository root.

| File or folder | How it is used |
| --- | --- |
| [openshift/subscription.yaml](openshift/subscription.yaml) | Installs the GitOps Operator through OLM, if it is not already installed. Apply directly as described in the guide. |
| [openshift/argocd.yaml](openshift/argocd.yaml) | Defines demo settings for the Operator-created default Argo CD instance. Rendered and merge-patched by the installer. |
| [openshift/promoter.yaml](openshift/promoter.yaml) | Optional instance patch for the Promoter lab. Rendered, then applied in [Promoter setup](../docs/2-install.md#gitops-promoter). |
| [openshift/web-terminal.yaml](openshift/web-terminal.yaml) | Optional instance patch for the [web terminal lab](../docs/3-walkthrough.md#11-web-terminal). |
| [kubernetes/](kubernetes) | ConfigMap patches for the upstream Argo CD installation. Rendered and applied by the installer. |
| [optional/](optional) | RBAC example used in the [web terminal lab](../docs/3-walkthrough.md#11-web-terminal). Render before applying so service accounts match the selected platform. |

Rendering uses the selected platform's files and the optional terminal RBAC example, writing them to `rendered/install/`. It renders the [canary Application](../labs/rollout-canary.yaml) and [blue/green Application](../labs/rollout-bluegreen.yaml) to matching files in `rendered/`; Argo CD renders their charts from Git. It excludes the OpenShift Subscription, which must be installed first. The installer applies base configuration. Run `bash scripts/demo.sh run prereqs` separately before the labs.

## Existing or custom installations

Setup detects Operator-managed instances on OpenShift and labelled upstream Argo CD servers on Kubernetes. Set `namespace` in your profile to choose one explicitly; also set `instance` for OpenShift. Existing versions are not upgraded automatically. Use a separate render directory per installation so backups match their instance.

- **OpenShift:** reuse the existing GitOps Subscription. Its `spec.config.env` → `ARGOCD_CLUSTER_CONFIG_NAMESPACES` must include the selected Argo CD namespace; preserve other entries. Setup merges demo namespace access into the ArgoCD CR and grants the current `oc whoami` user Argo CD admin access, adding `preferred_username` to its RBAC scopes. Existing RBAC rules and defaults, OAuth, server exposure, tracking, and global impersonation settings are preserved. Image Updater and Source Hydrator are enabled. Keep one instance per namespace.
- **Kubernetes:** reuse supports standard component names (`argocd-server`, `argocd-application-controller`, etc.) and a StatefulSet or Deployment controller. For custom component names, adapt the scripts or reuse a supported installation. A second upstream raw-manifest install is blocked when another server or an unresolved existing Argo CD API installation is detected, because CRDs and cluster bindings are shared. Operator-owned instances must use the Operator path. Setup patches only demo feature settings; it does not reapply installation manifests or CRDs to existing instances.
- **Feature requirements:** existing instances must support the target APIs and use annotation or annotation+label tracking. Setup stops rather than switching label tracking on existing apps. The [impersonation experiment](../docs/3-walkthrough.md#6-impersonation-an-allowed-sync-and-a-denied-sync) requires a separate, deliberate global setting on reused instances.
- **Namespace ownership:** All namespaces declared in the [prerequisite manifest](../labs/core.yaml) must be absent or already labelled as this demo. The AppProject `demo` must also be absent or demo-owned. Keep `demo-team` separate from workload namespaces; do not add their `argocd.argoproj.io/managed-by` label to it.
- **Separate rendering/installing:** run `bash scripts/render.sh --config demo.local.yaml`, review the output, then `bash scripts/install.sh openshift` (or `kubernetes`). Automatic discovery belongs to setup; direct installation uses the rendered target. Pass a custom output directory as the installer's second argument.
- **Argo CD CLI:** advanced experiments require a matching CLI. OpenShift provides the supported build through the console's Command Line Tools. Use your existing login and Argo CD Route/Ingress hostname.

[Back to the installation guide](../docs/2-install.md)
