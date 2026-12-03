# Installation files

Follow the [installation guide](../docs/install.md) in order. Run commands from the repository root.

| File or folder | How it is used |
| --- | --- |
| [openshift/subscription.yaml](openshift/subscription.yaml) | Installs the GitOps Operator through OLM, if it is not already installed. Apply directly as described in the guide. |
| [openshift/argocd.yaml](openshift/argocd.yaml) | Defines demo settings for the Operator-created default Argo CD instance. Rendered and merge-patched by the installer. |
| [openshift/promoter.yaml](openshift/promoter.yaml) | Optional instance patch for the Promoter lab. Rendered, then applied in walkthrough step 9. |
| [openshift/web-terminal.yaml](openshift/web-terminal.yaml) | Optional instance patch for the terminal demo in step 10. |
| [kubernetes/](kubernetes) | ConfigMap patches for the upstream Argo CD installation. Rendered and applied by the installer. |
| [optional/](optional) | Rollout and terminal RBAC examples used in walkthrough step 10. Review and apply separately. |

Rendering uses the selected platform's files and the optional terminal RBAC example, writing them to `rendered/install/`. It excludes the OpenShift Subscription, which must be installed first, and the optional Rollout example. The installer applies the base configuration and shared core lab; the walkthrough enables optional features as needed.

[Back to the demo](../README.md)
