---
title: Installation
---

# Installation

## 1. Prepare

Use a new or existing cluster with admin access. Install **Bash 4+, Git, Helm, jq, curl**, and **oc** (OpenShift) or **kubectl** (Kubernetes); log in to the cluster.

Fork and clone this repository, then run everything from its root:

```bash
cp demo.example.yaml demo.local.yaml
```

Edit your profile: set `repo_url` to your fork, `revision` to your pushed branch, and `platform` to `openshift` or `kubernetes`. Setup infers `repo_url` from Git `origin` and `revision` from the current branch when those fields are omitted; explicit profile values and flags take priority. Push your branch before setup so Argo CD can fetch it. New installations target **OpenShift GitOps 1.22** or **Argo CD 3.5.0**; existing installations need compatible APIs and annotation tracking. Keep credentials out of the profile.

The cluster must be able to pull the image in [chart values](https://github.com/MooseStack/argocd-gitops-demo/blob/main/apps/argocd-gitops-demo/values.yaml). If unavailable, [build and publish it](https://github.com/MooseStack/argocd-gitops-demo/blob/main/apps/README.md#build-and-publish-the-ubi-nginx-image) first. Private Git repositories also need read credentials; a public fork needs none for the starter demos.

## 2. Reuse or install

```bash
bash scripts/setup.sh --config demo.local.yaml
```

**Expect:** setup reuses a detected Argo CD installation, or installs it if absent. It writes settings to `rendered/`, configures the demo features, and applies prerequisite setup: namespaces, AppProject, service accounts, and permissions. No demo web apps yet. Setup waits for the base controllers and prints UI and login instructions. When GitHub App IDs are configured, it also loads the private key and creates the repository read/write and Promoter credential Secrets automatically. Incomplete credential configuration stops setup before cluster changes.

| Platform | Installation and UI access |
| --- | --- |
| OpenShift | Reuses the detected Operator-managed instance; installs the GitOps Operator/default instance if absent. Open the printed server Route. |
| Kubernetes | Reuses upstream Argo CD without reinstalling/upgrading it; otherwise installs in `argocd`. Keep your existing UI URL, or expose `svc/argocd-server` through an Ingress with a hostname and TLS. |

With one detected installation, selection is automatic and remembered in the render directory. With several, set `namespace` (and `instance` on OpenShift) in your profile; these settings always take priority. On OpenShift, an unused namespace can host a separate Operator-managed instance; include it in the Operator’s cluster-config namespaces first.

Setup preserves existing access lists, login/RBAC, tracking, and global impersonation settings unless `--enable-impersonation` is requested. It adds demo namespace access, enables RollingSync/tenant notifications, and restarts affected upstream controllers. Saved settings support [cleanup](4-cleanup.md); workloads stay in labelled `demo-*` namespaces. Setup refuses unlabelled namespace/project collisions. [Custom installation limits](https://github.com/MooseStack/argocd-gitops-demo/blob/main/install/README.md#existing-or-custom-installations).

## 3. Verify installation

Confirm setup completed and use the printed UI/login instructions to access Argo CD. On Kubernetes, [configure the demo app's Ingress](https://github.com/MooseStack/argocd-gitops-demo/blob/main/apps/README.md#view-the-page) before running labs that use the page URL.

Continue with the [lab walkthrough](3-walkthrough.md) to deploy the starter examples and test Git changes. Optional setup below is needed only for the corresponding labs.

## Optional lab prerequisites

Rerun setup with the options for the labs you want. Keep the same profile and output directory. For example, prepare Image Updater and Promoter together:

```bash
bash scripts/setup.sh --config demo.local.yaml --with-image-updater --with-promoter
```

| Option | Automated work |
| --- | --- |
| `--with-image-updater` | Kubernetes: install the pinned controller when absent and wait for its CRD and Deployment. OpenShift: wait for the Operator-managed controller enabled by base setup. |
| `--with-promoter` | Kubernetes: install the pinned headless controller when absent and wait for readiness. OpenShift: enable the integration, request its serving certificate, and wait for the APIService. |
| `--enable-impersonation` | Explicitly enable global sync impersonation, including on a reused instance; retain the previous setting for cleanup. |
| `--github-key FILE` | Load GitHub App credentials from this file instead of `.demo-secrets/github-app.pem`; requires both App IDs in the profile or flags. |

Existing standard Kubernetes controllers are reused without reapplying their installation manifests. Conflicting controller locations or existing APIs without the expected controller stop installation for inspection. OpenShift add-ons are configured through the selected ArgoCD resource. Kubernetes add-on controllers and shared CRDs remain installed after demo cleanup. On OpenShift, restoring the saved instance settings also restores its previous add-on toggles.

### Image Updater

```bash
bash scripts/setup.sh --config demo.local.yaml --with-image-updater
```

This replaces the manual controller download, installation, and readiness checks. Kubernetes uses Image Updater **v1.1.0**; OpenShift uses the version supplied by its Operator.

### Sync impersonation

New installations enable impersonation. For a reused instance where it is disabled:

```bash
bash scripts/setup.sh --config demo.local.yaml --enable-impersonation
```

This setting affects every Application managed by that instance. Setup saves its previous value for [cleanup](4-cleanup.md). Omit the flag to preserve the existing setting. The [official guide](https://argo-cd.readthedocs.io/en/release-3.5/operator-manual/app-sync-using-impersonation/) explains impersonation; `run impersonation` refuses to proceed while it is disabled.

### Source integrity

Use a local GnuPG signing key. Export only its public key into Argo CD. For a dedicated demo key, use `gpg --quick-generate-key 'GitOps Demo <gitops-demo@example.test>' rsa3072 sign 1d` and complete the interactive key setup. Get the long key ID with `gpg --list-secret-keys --keyid-format LONG`.

```bash
export SIGNING_KEY=YOUR_GPG_LONG_KEY_ID
mkdir -p .demo-secrets
gpg --armor --export "$SIGNING_KEY" > .demo-secrets/demo-public.asc
argocd gpg add --from .demo-secrets/demo-public.asc
argocd gpg list
```

Log in with an Argo CD admin account before importing the public key. Save `gpg_key_id` in your profile for later runs, or pass it explicitly to setup:

```bash
bash scripts/setup.sh --config demo.local.yaml --gpg-key-id "$SIGNING_KEY"
```

### GitHub credentials

The supplied SCM example uses GitHub. Create a GitHub App installed on your fork with **Contents**, **Checks**, and **Pull requests** read/write permissions. Download its private key into `.demo-secrets/github-app.pem` (ignored by Git). Give the key file owner-only permissions. A public repository still needs push credentials for hydration.

```bash
# Add github_app_id and github_installation_id to your existing demo.local.yaml.
chmod 600 .demo-secrets/github-app.pem
bash scripts/setup.sh --config demo.local.yaml --with-promoter
```

Setup creates distinct read and write repository Secrets plus the Promoter credential Secret without printing private key contents. Use `--github-key FILE` for another key location and `--output DIR` for a custom render directory. Creating/installing the GitHub App and downloading its private key remain account-owner steps. For another SCM, adapt ScmProvider/GitRepository and credentials using the [versioned Promoter guide](https://github.com/argoproj-labs/gitops-promoter/blob/v0.35.0/docs/integrating-with-argocd/tutorial.md).

### GitOps Promoter

```bash
bash scripts/setup.sh --config demo.local.yaml --with-promoter
```

GitHub credentials can be configured in the same run as described above. Kubernetes uses the headless **v0.35.0** controller; an optional dashboard and its cert-manager integration remain separate. OpenShift setup handles the Operator patch, service annotation, certificate wait, and APIService readiness automatically. It uses the public `tls.crt` for trust.

Credentials are required to run the promotion labs, but the controller can be installed before the GitHub App is ready. Before the [Hydrator lab](3-walkthrough.md#8-source-hydrator-review-the-rendered-manifests-in-git), ensure the commit server is running. Follow the walkthrough to initialize remote branches and deploy the lab resources.

[Script options](https://github.com/MooseStack/argocd-gitops-demo/blob/main/scripts/README.md)

[← Previous: Feature coverage](1-features.md) · [Next: Feature walkthrough →](3-walkthrough.md) · [Documentation home](index.md)
