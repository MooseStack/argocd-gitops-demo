# Installation

Run commands from the repository root. Choose **OpenShift** for the main demo path or **Kubernetes** for an upstream installation.

For automated setup, edit `demo.local.yaml` from [the example](../demo.example.yaml), then run:

```bash
bash scripts/setup.sh --config demo.local.yaml
```

This renders settings, installs the OpenShift Operator if needed, configures Argo CD, and applies the shared core lab. Continue with the [walkthrough](walkthrough.md). For manual setup or an existing installation, follow the steps below.

1. [Check prerequisites and set your variables](#1-check-prerequisites-and-set-your-variables).
2. Install using [OpenShift](#2a-openshift) **or** [Kubernetes](#2b-kubernetes).
3. [Check the installation](#3-check-the-installation), then start the [walkthrough](walkthrough.md).
4. Return to [GitHub credentials](#optional-github-credentials-for-hydration-and-promotion) only when you reach hydration, promotion, or Git write-back.

See the [installation file guide](../install/README.md) to understand which YAML files are applied directly and which are rendered.

## 1. Check prerequisites and set your variables

Use one disposable OpenShift cluster and administrative access for installation. Runtime labs use restricted AppProjects, namespace-specific RoleBindings, and non-root workloads. Dev, stage, and prod are namespaces on this same cluster. OpenShift is the default platform; the optional upstream Kubernetes installation path below also uses a single cluster.

Install Git, Helm, jq, curl, and `oc`. Use Bash 4+ for the shell helpers. GitHub write access is needed only for hydration, promotion, Git write-back, and signed-commit pushes. The basic labs work with a public fork and no repository credentials. Configure pull credentials first if the fork is private. Registry access to Docker Hub is needed for the small web app; use a mirror and adjust the chart and ImageUpdater together if needed. The optional upstream Kubernetes path uses `kubectl`.

```bash
export REPO_URL=https://github.com/moosestack/argocd-gitops-demo.git
export REVISION=main
export ARGOCD_INSTANCE=openshift-gitops
```

Commit and push this repository's application sources in [apps/](../apps) to the selected revision before deploying. `rendered/` is local configuration, not an Argo CD source. Re-rendering rewrites the known generated files, so make durable changes in the [lab manifests](../labs) and [installation settings](../install), shell helpers, or render arguments. Use separate `--output` directories for different platforms.

For repeatable sessions, save the same settings in a local YAML profile based on [demo.example.yaml](../demo.example.yaml) and render with `bash scripts/render.sh --config demo.local.yaml`. Use this command again after editing the profile for optional labs. CLI flags override profile values; pass `--config` each time. Keep separate output directories for OpenShift and Kubernetes.

## 2a. OpenShift

Install **Red Hat OpenShift GitOps 1.22** through OperatorHub, or use the supplied Subscription on a cluster where the Operator is not already installed:

```bash
oc get packagemanifest openshift-gitops-operator -n openshift-marketplace \
  -o jsonpath='{.status.channels[*].name}'
# Verify gitops-1.22 is offered by the catalog first.
oc apply -f install/openshift/subscription.yaml
oc get csv -n openshift-operators -w
```

Wait for the GitOps CSV to report `Succeeded`. For an existing installation, select the 1.22 channel using its existing Subscription instead of creating a duplicate. The catalog determines the available patch version.

The default instance must be **cluster-scoped** for Applications/ApplicationSets/notifications in other namespaces. The supplied Subscription sets `spec.config.env` → `ARGOCD_CLUSTER_CONFIG_NAMESPACES` to `openshift-gitops`, the namespace of the Operator-created default instance. For an existing Subscription, ensure this namespace is included while preserving the existing namespaces and other environment entries (`oc edit subscription openshift-gitops-operator -n openshift-operators`). If choosing a custom namespace, add it before creating the instance. Wait for the Operator Deployment to roll out with any configuration changes.

```bash
export ARGOCD_NAMESPACE=openshift-gitops
bash scripts/render.sh --platform openshift \
  --repo-url "$REPO_URL" --revision "$REVISION" \
  --namespace "$ARGOCD_NAMESPACE" --instance "$ARGOCD_INSTANCE"
bash scripts/install.sh openshift
oc get argocd "$ARGOCD_INSTANCE" -n "$ARGOCD_NAMESPACE"
oc get pods -n "$ARGOCD_NAMESPACE" -w
oc get routes -n "$ARGOCD_NAMESPACE"
```

Use the generated server Route for the UI. The reencrypt Route uses the cluster ingress certificate externally and TLS to the Argo CD server. The helper configures the existing `openshift-gitops` ArgoCD CR in `openshift-gitops`; it does not create an additional instance. It merge-patches the demo settings while preserving existing OpenShift OAuth and resource settings. The RBAC policy grants Argo CD admin access to user `admin`, group `cluster-admin`, and the default `system:cluster-admins` / `cluster-admins` groups. Configuration belongs in the CR because the Operator reconciles generated ConfigMaps. The manifest enables the Image Updater, notifications, and Source Hydrator. The helper adds namespace-scoped demo permissions; review existing default-instance permissions before using a shared cluster.

Use one Argo CD instance per namespace. The installer targets the existing default instance, rejects a namespace containing a different instance, and waits for the selected instance to become Available. Run this demo on a disposable cluster: feature settings such as sync impersonation affect every Application managed by that instance.

Verify installed APIs rather than relying only on version labels:

```bash
oc explain argocd.spec.imageUpdater --api-version=argoproj.io/v1beta1
oc explain argocd.spec.sourceHydrator --api-version=argoproj.io/v1beta1
oc explain argocd.spec.applicationSet.sourceNamespaces --api-version=argoproj.io/v1beta1
oc get crd imageupdaters.argocd-image-updater.argoproj.io
```

Enable the web terminal in its walkthrough step. Enable Promoter separately, including its serving certificate, when reaching the promotion step. Kubernetes upstream install bundles are not used to overwrite Operator-managed components.

## 2b. Kubernetes

The helper installs **Argo CD v3.5.0**, including the commit server and Source Hydrator. It configures annotation tracking, tenant namespaces, notifications, progressive syncs, impersonation, and the web terminal. SCM and PR generators remain disabled; the demo uses a list generator.

```bash
export ARGOCD_NAMESPACE=argocd
bash scripts/render.sh --platform kubernetes \
  --repo-url "$REPO_URL" --revision "$REVISION" --namespace "$ARGOCD_NAMESPACE"
kubectl config current-context
bash scripts/install.sh kubernetes
kubectl get pods -n "$ARGOCD_NAMESPACE"
kubectl port-forward -n "$ARGOCD_NAMESPACE" svc/argocd-server 8080:443
```

Open `https://localhost:8080` and log in as `admin` using the initial password:

```bash
argocd admin initial-password -n "$ARGOCD_NAMESPACE"
argocd login localhost:8080 --username admin --insecure
```

The `--insecure` flag is for this local port-forward and its self-signed certificate. The installer defaults to an unmanaged upstream installation; do not run it over an Operator-owned instance. `ARGOCD_VERSION` can override the pinned version for experiments, but the validation schemas and feature coverage target 3.5.0.

Install optional controllers only when reaching those labs:

```bash
# Image Updater's CRD-based 1.1 API, matching the supplied examples.
curl -fsSL https://raw.githubusercontent.com/argoproj-labs/argocd-image-updater/v1.1.0/config/install.yaml |
  bash scripts/namespace-install.sh "$ARGOCD_NAMESPACE" |
  kubectl apply --server-side -n "$ARGOCD_NAMESPACE" -f -
kubectl get deployments -n "$ARGOCD_NAMESPACE"

# Promoter controller only: no dashboard certificate dependency.
kubectl apply --server-side \
  -f https://github.com/argoproj-labs/gitops-promoter/releases/download/v0.35.0/install-without-ui.yaml
kubectl get deployments -n promoter-system
```

Wait for the optional controllers' Deployments to become available before using their labs. For the optional upstream Promoter dashboard, use its pinned `install-with-dashboard-cert-manager.yaml` bundle after installing cert-manager. The headless controller is sufficient for the promotion lab. Do not install a second Promoter controller if one already manages these namespaces.

## 3. Check the installation

The examples below use OpenShift. For upstream Kubernetes, replace `oc` with `kubectl`.

```bash
oc apply --dry-run=server -f rendered/core.yaml
oc apply --dry-run=server -f rendered/applicationsets.yaml
oc get pods -n "$ARGOCD_NAMESPACE"
oc get sa -n "$ARGOCD_NAMESPACE"
oc get appprojects -n "$ARGOCD_NAMESPACE"
```

Check that RoleBinding subjects match the service accounts in your distribution. Upstream defaults and OpenShift GitOps naming are generated separately. OpenShift manages workload namespace access through labels; explicit demo RoleBindings also grant the controller `edit` in dev/stage/prod/verified. The isolation namespace deliberately does not get this RoleBinding. Because sync impersonation is enabled globally, the ordinary demo project maps destinations to a `demo-deployer` account in each workload namespace. These accounts can manage only ConfigMaps, Services, and Deployments; the controller can impersonate each named account. The isolation project instead uses the deliberately limited `demo-syncer` account.

The tenant namespace `demo-team` deliberately has no `argocd.argoproj.io/managed-by` label. The Operator creates its separate `managed-by-cluster-argocd` / ApplicationSet / notifications labels from the source namespace configuration. Mixing the workload `managed-by` label into this tenant namespace prevents those Operator-managed resources from being created.

The installer does not install the Argo CD CLI onto your workstation. On OpenShift, download the supported build from the console's Command Line Tools area as described in the [1.21 documentation](https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.21). On Kubernetes, select the upstream CLI matching your server version.

## Optional: GitHub credentials for hydration and promotion

The supplied SCM example uses GitHub. Create a GitHub App installed on your fork with **Contents**, **Checks**, and **Pull requests** read/write permissions. Download its private key into `.demo-secrets/github-app.pem` (ignored by Git). Give the key file owner-only permissions. A public repository still needs push credentials for hydration.

```bash
mkdir -p .demo-secrets
chmod 700 .demo-secrets
chmod 600 .demo-secrets/github-app.pem

# Retain your earlier platform/namespace/revision options and add these IDs.
bash scripts/render.sh --platform openshift \
  --repo-url "$REPO_URL" --revision "$REVISION" --namespace "$ARGOCD_NAMESPACE" --instance "$ARGOCD_INSTANCE" \
  --github-app-id 123456 --github-installation-id 789012
bash scripts/configure-github.sh
```

The helper automatically uses `oc` for the OpenShift profile. For upstream Kubernetes, render with `--platform kubernetes`; the helper then uses `kubectl`. It creates distinct read and write repository Secrets plus the Promoter credential Secret and does not print private key contents. For another SCM, adapt ScmProvider/GitRepository and credentials using the [versioned Promoter guide](references.md).


[Continue to the walkthrough](walkthrough.md) · [Back to the demo](../README.md)
