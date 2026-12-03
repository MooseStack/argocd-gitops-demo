# Application sources

Argo CD reads these files from the repository URL and revision you choose when rendering. Commit and push changes before expecting an Application to update.

| Folder | Purpose |
| --- | --- |
| [argocd-gitops-demo/](argocd-gitops-demo) | Helm chart for the small non-root web app used by most labs |
| [config-only/](config-only) | A ConfigMap used by the impersonation and source integrity labs |
| [forbidden/](forbidden) | A ServiceAccount that the impersonated identity must fail to create |

To change the web page or image, edit [argocd-gitops-demo/values.yaml](argocd-gitops-demo/values.yaml). The [env/](argocd-gitops-demo/env) files demonstrate Argo CD's Helm values-file glob support. Applications set their environment through Helm overrides.

The Deployment includes a checksum of the page ConfigMap, so changing any page value triggers a pod rollout and refreshes the displayed content during the demo.

Check the chart locally from the repository root:

```bash
helm lint apps/argocd-gitops-demo
helm template demo apps/argocd-gitops-demo
```

These changes can affect several labs at once. Run the walkthrough's failure experiments before starting promotion, or use a separate demo branch.

[Back to the demo](../README.md) · [Walkthrough](../docs/walkthrough.md)
