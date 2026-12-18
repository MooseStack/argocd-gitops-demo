---
title: Installation
---

# Installation

## 1. Prepare

- Install **Bash 4+, Git, Helm, jq, curl**, and **oc** or **kubectl**.
- Log in to an OpenShift or Kubernetes cluster with admin access. 

Clone the MooseStack repository. From its root:

```bash
cp demo.example.yaml demo.local.yaml
```

Set these values in your profile, then push your branch:

```yaml
platform: openshift # or kubernetes
repo_url: https://github.com/MooseStack/argocd-gitops-demo.git
revision: main
```

Keep credentials out of the profile. The public repository needs none for starter labs. Ensure the cluster can pull the [demo image](../apps/argocd-gitops-demo/values.yaml), or [build and publish it](../apps/README.md#build-and-publish-the-ubi-nginx-image).

## 2. Reuse or install

```bash
bash scripts/setup.sh --config demo.local.yaml \
     --with-notifications \
     --with-image-updater \
     --with-promoter \
     --with-rollouts \
     --enable-openshift-console-plugin \
     --enable-impersonation
```

Setup reuses an existing Argo CD or installs **OpenShift GitOps 1.22** / **Argo CD 3.5.0**. It waits for controllers and prints login instructions. It does not deploy demo apps yet.

Setup creates the watched namespaces (`demo-team`, `demo-notifications`, and `demo-image-updater`) before enabling the controllers, so Notifications and Image Updater can become ready on the first run. The lab prerequisites command below creates the remaining shared namespaces and permissions.

- **OpenShift:** enables Notifications, Image Updater, and Source Hydrator on the selected instance. The Image Updater watches the Argo CD namespace and `demo-image-updater`, polling every minute for this demo. The flags also wait for Notifications/Image Updater and enable Promoter. Open the printed Route.
- **Kubernetes:** includes Notifications and Source Hydrator in the base installation; the flags install Image Updater and Promoter. Use your existing UI endpoint or expose the server through an Ingress.

These controllers need no GitHub App or signing key to install. Git write credentials are needed for the Hydrator and Promoter labs.

`--enable-impersonation` prepares the impersonation lab, including on reused instances. It enables sync impersonation for every Application on the instance.

On OpenShift, add `--enable-openshift-console-plugin` to enable the [GitOps console plugin](https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.21/html/argo_cd_applications/working-with-gitops-console-plugin). Setup preserves other enabled plugins and records the addition for cleanup. Refresh the OpenShift console after setup to see the GitOps navigation menu.

Rerun the same command to update settings. Setup replaces stale backups from a different instance UID automatically. With multiple installations, set `namespace` and, on OpenShift, `instance` in your profile. [Custom installation requirements](../install/README.md#existing-or-custom-installations).

## 3. Run the labs

Add `--demo-prereqs` to the setup command or run `bash scripts/demo.sh run prereqs` separately to create shared namespaces and permissions. Open Argo CD using the printed login instructions, then follow the [walkthrough](3-walkthrough.md). Kubernetes users should [configure the demo app's Ingress](../apps/README.md#view-the-page) for labs that use its URL.

## Optional lab prerequisites

Use the same profile for every setup run. If you use `--output DIR`, pass it to all later commands too.

### Image Updater

Ready after the install command above. If you omitted its flag, rerun setup with `--with-image-updater`.

### Argo Rollouts

Add `--with-rollouts` for the canary and blue/green labs:

```bash
bash scripts/setup.sh --config demo.local.yaml --with-rollouts
```

On OpenShift, this creates a cluster-scoped `RolloutManager` in the selected Argo CD namespace through the GitOps Operator. On Kubernetes, it installs the [upstream v1.10.2 controller](https://github.com/argoproj/argo-rollouts/releases/tag/v1.10.2) in `argo-rollouts`. Setup reuses a compatible existing controller and waits for the CRDs and controller to be ready. Custom scopes or conflicting installations require manual configuration. A custom OpenShift installation namespace must be permitted by the Operator's `CLUSTER_SCOPED_ARGO_ROLLOUTS_NAMESPACES` setting.

CRDs alone do not start a controller: a Rollout can remain Synced/Progressing with no status or pods. Existing Rollouts reconcile once the controller is ready; no Application reapply is needed. Install the [Rollouts CLI plugin](https://argo-rollouts.readthedocs.io/en/stable/installation/#kubectl-plugin-installation) separately for interactive promotion commands. Cleanup preserves this shared controller, as it does other installed controllers and CRDs.

### Sync impersonation

Ready after the install command above. If you omitted `--enable-impersonation`, rerun setup with it. Without the flag, reused instances retain their existing setting.

### Source integrity

Install **GnuPG** and the **Argo CD CLI**, then log in as an Argo CD admin and prepare the signing key:

```bash
bash scripts/argocdlogin.sh
bash scripts/configure-integrity.sh
SIGNING_KEY=$(cat rendered/.integrity-key-id)
export SIGNING_KEY
```

For Kubernetes, pass `--server HOST[:PORT]` to login. The helper loads `demo.local.yaml`, creates a passwordless demo key valid for one day when no key is configured, imports only its public key, and renders the lab. The export loads its saved key ID for the walkthrough; use the same shell when switching clones. Private keys stay in your local GnuPG keyring.

Use `--gpg-key-id ID` for an existing local signing key. Reruns, setup, and rendering reuse the saved key ID in the same output directory; profile/CLI key IDs take priority. Pass `--config FILE` or `--output DIR` when needed.

### GitHub credentials

For Hydrator and Promoter, create a GitHub App installed on `MooseStack/argocd-gitops-demo` with **Contents**, **Checks**, and **Pull requests** read/write permissions.

1. Download its private key to `.demo-secrets/github-app.pem`.
2. Add `github_app_id` and `github_installation_id` to your profile.
3. Rerun setup:

```bash
chmod 600 .demo-secrets/github-app.pem
bash scripts/setup.sh --config demo.local.yaml --with-promoter
```

Setup creates the repository and Promoter credential Secrets. Use `--github-key FILE` for another key location.

### GitOps Promoter

Ready after the install command above. If omitted, rerun setup with `--with-promoter`. Configure GitHub credentials above, then follow the [Hydrator lab](3-walkthrough.md#8-source-hydrator-review-the-rendered-manifests-in-git) before the Promoter lab. Ensure the commit server is running.

[Script options](../scripts/README.md) · [Cleanup](4-cleanup.md)

[← Previous: Feature coverage](1-features.md) · [Next: Feature walkthrough →](3-walkthrough.md) · [Documentation home](index.md)
