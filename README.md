# Argo CD / OpenShift GitOps demo

See Git changes become running applications on one cluster, with dev, stage, and prod in separate namespaces. Demonstrates ApplicationSets and RollingSync, resource tracking, notifications, Helm, and optional image automation and Git promotion.

**[Browse the documentation site →](https://moosestack.github.io/argocd-gitops-demo/)** · [Documentation index](docs/index.md) · [Start with feature coverage](docs/1-features.md)

| Guide | Use it for |
| --- | --- |
| [1. Feature coverage](docs/1-features.md) | Versions, support, maturity, and references |
| [2. Installation](docs/2-install.md) | Prepare the cluster and optional lab prerequisites |
| [3. Feature walkthrough](docs/3-walkthrough.md) | Starter labs, failure experiments, image automation, and promotion |
| [4. Cleanup](docs/4-cleanup.md) | Remove the demo |
| [Script reference](scripts/README.md) | Individual commands and configuration options |
| [Application guide](apps/README.md) | Chart settings, Route/Ingress access, and image builds |

### GitHub Pages

In the repository's **Settings → Pages → Build and deployment**, select **GitHub Actions** as the source. Push these changes to `main`, or run **Documentation Pages** from the Actions tab after the workflow is pushed. The workflow publishes only `docs/`. Each guide has a shared navigation menu, section links, and a link back to the index. Reference guides link to the source repository.

For a fork, use `https://<owner>.github.io/<repository>/` as the site URL and update the documentation-site link above.
