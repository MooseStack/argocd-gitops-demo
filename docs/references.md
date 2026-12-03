# Reference versions

These are the primary implementation references. The supplied release articles establish Red Hat feature milestones; upstream versioned documentation establishes the resource fields used in the labs.

| Area | Reference |
| --- | --- |
| Argo CD resources | [v3.5.0 CRDs](https://github.com/argoproj/argo-cd/tree/v3.5.0/manifests/crds) |
| Tenant Applications | [Applications in any namespace](https://argo-cd.readthedocs.io/en/release-3.5/operator-manual/app-any-namespace/) |
| Tenant ApplicationSets | [ApplicationSets in any namespace](https://argo-cd.readthedocs.io/en/release-3.5/operator-manual/applicationset/Appset-Any-Namespace/) |
| Progressive Syncs | [RollingSync](https://argo-cd.readthedocs.io/en/release-3.5/operator-manual/applicationset/Progressive-Syncs/) |
| Source Hydrator | [3.5 guide](https://argo-cd.readthedocs.io/en/release-3.5/user-guide/source-hydrator/) |
| Source verification | [3.5 GnuPG policies](https://argo-cd.readthedocs.io/en/release-3.5/user-guide/source-integrity-git-gpg/) |
| Impersonation | [3.5 guide](https://argo-cd.readthedocs.io/en/release-3.5/operator-manual/app-sync-using-impersonation/) |
| Upgrade behavior / Helm 4 | [3.4 → 3.5](https://argo-cd.readthedocs.io/en/release-3.5/operator-manual/upgrading/3.4-3.5/) |
| Image Updater | [v1.1.0 API and installation](https://github.com/argoproj-labs/argocd-image-updater/tree/v1.1.0) |
| GitOps Promoter | [v0.35.0 tutorial](https://github.com/argoproj-labs/gitops-promoter/blob/v0.35.0/docs/integrating-with-argocd/tutorial.md) |
| GitOps Promoter schemas | [v0.35.0 CRDs](https://github.com/argoproj-labs/gitops-promoter/tree/v0.35.0/config/crd/bases) |
| OpenShift lifecycle / console | [GitOps 1.22 documentation](https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.22) |

Promoter 0.35 does not use the newer `orderCommitStatusRef` API. Do not combine these manifests with examples copied from the latest Promoter docs without migrating the strategy. Red Hat's bundled component versions can differ from upstream; use `kubectl explain` and server dry-run for the installed CRDs, especially for the ImageUpdater API and Operator fields.
