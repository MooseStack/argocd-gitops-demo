# Cleanup

Run these commands from the repository root after the [walkthrough](walkthrough.md). Keep the `ARGOCD_NAMESPACE` and `ARGOCD_INSTANCE` variables from installation set. For a new shell, recover them from the settings used to install:

```bash
export ARGOCD_NAMESPACE=$(jq -er .namespace rendered/settings.json)
export ARGOCD_INSTANCE=$(jq -er .instance rendered/settings.json)
```

The examples use OpenShift's `oc`; use `kubectl` for upstream Kubernetes. If you used `--output DIR`, substitute that folder for `rendered` below.

Use the same rendered settings and cluster context used for installation. These commands remove demo resources; inspect names before running them. They do not uninstall shared Operators or CRDs.

## Stop promotion and Applications

If installed, remove the promotion resources first so they cannot create or merge more PRs:

```bash
oc delete -f rendered/promoter.yaml --ignore-not-found
oc delete applicationset demo-environments -n demo-team --ignore-not-found
oc delete applications -n demo-team -l demo.gitops/part-of=argocd-gitops-demo --ignore-not-found
oc delete applications -n "$ARGOCD_NAMESPACE" -l demo.gitops/part-of=argocd-gitops-demo --ignore-not-found
oc delete imageupdater demo-images -n "$ARGOCD_NAMESPACE" --ignore-not-found
oc delete appprojects -n "$ARGOCD_NAMESPACE" -l demo.gitops/part-of=argocd-gitops-demo --ignore-not-found
```

Skip commands for CRDs that were never installed. Wait for any Application finalizers to complete before deleting workload namespaces; do not strip finalizers to hide a failed cleanup. Directly created Applications do not have a cascading deletion finalizer; deleting their demo namespaces below removes remaining workloads.

```bash
oc delete namespace demo-team demo-dev demo-stage demo-prod demo-isolation demo-verified --ignore-not-found
oc delete secret demo-repository demo-repository-write demo-promoter-github demo-github-webhook \
  -n "$ARGOCD_NAMESPACE" --ignore-not-found
```

If the webhook reference was configured on the OpenShift instance, remove its `spec.webhookSecrets.github` entry before deleting the referenced Secret. Remove imported demo GPG public keys through `argocd gpg rm YOUR_DEMO_KEY_ID` only if no other Application depends on them.

## Optional component teardown

If you installed the dedicated OpenShift demo instance, delete that specific CR only after its Applications are gone:

```bash
oc delete argocd "$ARGOCD_INSTANCE" -n "$ARGOCD_NAMESPACE"
```

Keep the GitOps Operator and its default instance if they predated this demo. For upstream installations, remove Argo CD or optional controllers only if the cluster/namespace was dedicated to this exercise; their install bundles contain cluster-scoped RBAC and CRDs, which may be shared. Deleting a CRD also deletes all of its resources.

On your fork, close remaining promotion PRs and remove the six `environment/*` branches plus `demo-signed` after confirming nothing uses them. Branch deletion is intentionally not automated. Remove locally saved GitHub keys, webhook tokens, session tokens, and generated output when no longer needed. Revoke the temporary GitHub App installation if it was created exclusively for the demo.

[Back to the demo](../README.md)
