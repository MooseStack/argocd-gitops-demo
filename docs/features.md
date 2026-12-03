# Feature coverage

Maturity below is the status reported by the supplied release articles, not a statement about every upstream distribution. Use the newest target version for the complete suite; these manifests are not a 1.19-compatible installation profile.

| Feature | Release milestone | Demonstration | Platform |
| --- | --- | --- | --- |
| Image Updater | 1.19 TP → 1.21 GA | Registry polling updates a running app; optional Git write-back | Both; separate controller on Kubernetes |
| Annotation resource tracking | 1.19 default | Inspect tracking IDs and copy metadata to a different ConfigMap | Both |
| Notifications in any namespace | 1.19 | Tenant-owned trigger sends a webhook to an in-cluster log sink | Both |
| Argo CD 3.1 | 1.19 bundled version | Historical baseline; full suite targets 3.5 | Both |
| Red Hat Argo CD CLI | 1.21 GA | Download supported CLI on OpenShift, login, session-token automation | Red Hat download is OpenShift-specific; CLI flow works on both |
| Web terminal Operator support | 1.21 | Operator toggle, Kubernetes exec permission, terminal in app UI | Operator toggle on OpenShift; upstream configuration on Kubernetes |
| Declarative webhook secrets | 1.21 | Reference a standalone Secret and verify propagation | OpenShift GitOps Operator |
| Console plugin | 1.19 DP → 1.21 TP → 1.22 GA | Applications, ApplicationSets, progressive steps, projects, ImageUpdater, optional Rollouts | OpenShift |
| Argo CD 3.4 UI filters | 1.21 | Filter by annotation/status and clear filters | Both |
| Helm values-file globs | 1.21 | Load two override files using `env/*.yaml` | Both; Argo CD 3.4+ |
| Session-token CLI command | 1.21 | Save the current token for an API request | Both; Argo CD 3.4+ |
| GitOps Promoter 0.35 | 1.22 TP | Health-gated dev → stage promotion, production PR review | Both; GitHub App, writable fork |
| Source Hydrator | 1.22 TP | Helm → rendered YAML in preview branches → live branches | Both; write credentials, commit server |
| Expanded impersonation | 1.22 TP | ConfigMap allowed, ServiceAccount denied by tenant RBAC; inspect other operations | Both |
| ApplicationSets in any namespace | 1.22 GA | Tenant-owned ApplicationSet creates three environment apps | Both |
| Source Integrity Verification | 1.22 GA | Unsigned commit blocked, trusted signed commit accepted | Both; GnuPG |
| Argo CD 3.5 / Helm 4 | 1.22 | Inspect repo-server Helm version, render the chart | Both |
| ApplicationSets UI | 1.22 TP | Inspect generated apps and RollingSync from the new UI | Both; available UI feature depends on distribution |

## Sources

- [What's new in OpenShift GitOps 1.19](https://developers.redhat.com/blog/2026/01/12/whats-new-openshift-gitops-119)
- [What's new in OpenShift GitOps 1.21](https://developers.redhat.com/blog/2026/06/26/whats-new-openshift-gitops-121)
- [What's new in OpenShift GitOps 1.22](https://developers.redhat.com/blog/2026/10/06/whats-new-openshift-gitops-122)
- [Versioned API and feature references](references.md)

[Back to the demo](../README.md) · [Run the walkthrough](walkthrough.md)
