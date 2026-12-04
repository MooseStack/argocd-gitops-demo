---
title: Feature walkthrough
---

# Lab walkthrough

Complete [installation](2-install.md) first. Dev, stage, and prod share one cluster. Hydrator and Promoter form one workflow; the other labs can run independently. Budget 45–60 minutes for the full suite, plus registry/promotion polling.

Deploy the four starter labs (ApplicationSets, tracking, notifications, and Helm) together:

```bash
bash scripts/demo.sh basic
bash scripts/demo.sh observe applicationsets
bash scripts/demo.sh page
```

Or deploy one lab with `bash scripts/demo.sh run LAB`, then inspect it with `bash scripts/demo.sh observe LAB`. `run` applies prerequisite namespaces and permissions automatically. `observe` shows current evidence; rerun it while reconciliation progresses. These shortcuts use your configured cluster CLI and need no Argo CD CLI login. See the [script reference](https://github.com/MooseStack/argocd-gitops-demo/blob/main/scripts/README.md) for options.

The manual exercises below use `oc`; on Kubernetes, substitute `kubectl`. Log in with an Argo CD admin account for the CLI exercises. Tenant Applications have identifiers such as `demo-team/demo-dev`; control-plane Applications use their simple name. With custom rendered settings, substitute your output folder for `rendered` and pass `--output DIR` to script shortcuts.

Load the variables used by the exercises:

```bash
export ARGOCD_NAMESPACE="$(jq -r .namespace rendered/settings.json)"
export ARGOCD_INSTANCE="$(jq -r .instance rendered/settings.json)"
export REPO_URL="$(jq -r .repo_url rendered/settings.json)"
export REVISION="$(jq -r .revision rendered/settings.json)"
```

## Choose a route

| Route | Steps | Extra setup |
| --- | --- | --- |
| Basic demo | [1. ApplicationSets](#1-applicationsets-in-a-tenant-namespace-and-rollingsync), [2. Tracking](#2-annotation-tracking-and-copied-metadata), [3. Notifications](#3-notifications-owned-by-the-tenant), [5. Helm and CLI](#5-helm-globs-helm-4-ui-filters-and-the-cli) | Completed installation and CLI login |
| Image automation | [4. Image Updater](#4-image-updater-registry-change-to-running-application) | [Image Updater setup](2-install.md#image-updater) and registry access |
| Access and trust | [6. Impersonation](#6-impersonation-an-allowed-sync-and-a-denied-sync), [7. Source integrity](#7-source-integrity-unsigned-blocked-trusted-signature-accepted) | GnuPG signing key for step 7 |
| Git promotion | [8. Hydrator](#8-source-hydrator-review-the-rendered-manifests-in-git), then [9. Promoter](#9-gitops-promoter-health-gates-and-a-production-pr) | [GitHub credentials](2-install.md#github-credentials), commit server, [Promoter setup](2-install.md#gitops-promoter) |
| OpenShift extras | [10. Console, terminal, webhooks](#10-openshift-console-terminal-and-webhook-secrets) | OpenShift and the prerequisites listed in that step |

Each step gives commands, what to show, and expected results. A failure is intentional only where it is marked **Expected failure** or described as a failure experiment. Recover before continuing.

## 1. ApplicationSets in a tenant namespace and RollingSync

[Official docs: RollingSync](https://argo-cd.readthedocs.io/en/release-3.5/operator-manual/applicationset/Progressive-Syncs/#rollingsync).

**Script deployment:**

```bash
bash scripts/demo.sh run applicationsets
bash scripts/demo.sh observe applicationsets
```

Or deploy manually and inspect:

```bash
oc apply --dry-run=server -f rendered/applicationsets.yaml
oc apply -f rendered/applicationsets.yaml
oc get applicationsets,applications -n demo-team -w
```

**Show:** the ApplicationSet lives in `demo-team`, outside the Argo CD installation namespace. Its list generator creates dev, stage, and prod Applications. The AppProject explicitly admits `demo-team` through `sourceNamespaces`. The ApplicationSet uses RollingSync, with steps ordered dev → stage → prod. Child Applications intentionally do not enable automated sync: RollingSync controls their operations.

Each app loads shared defaults plus its [dev](../apps/argocd-gitops-demo/values-dev.yaml), [stage](../apps/argocd-gitops-demo/values-stage.yaml), or [prod](../apps/argocd-gitops-demo/values-prod.yaml) values file. Edit its message, commit, and push to update only that environment.

Wait for all three to become Healthy/Synced. Open the ApplicationSet details page and inspect generated Applications and rolling steps. In Argo CD 3.5, inspect the preview ApplicationSets UI if exposed by your distribution. OpenShift's console steps are covered in section 10.

**Change:** set `replicaCount: 2` in [the chart values](https://github.com/MooseStack/argocd-gitops-demo/blob/main/apps/argocd-gitops-demo/values.yaml), commit, and push to `$REVISION`. Observe dev update before stage and prod. To make the hold visible, use a temporary invalid image tag in the Git source. Dev stays unhealthy and later steps wait. Restore the valid tag with another commit to recover. These changes affect every app using this chart, so perform the failure experiment before the later image/promotion labs or use a dedicated demo branch.

```bash
oc get applicationset demo-environments -n demo-team -o yaml
bash scripts/demo.sh page
```

Open the Route/Ingress URL printed by `page` to see the environment and Git-managed page message; run its printed `curl` command to test HTTP access. If no hostname is found, wait for sync or [configure exposure](https://github.com/MooseStack/argocd-gitops-demo/blob/main/apps/README.md#view-the-page). With custom rendered settings, pass `--output DIR` to `page`.

## 2. Annotation tracking and copied metadata

[Official docs: Resource tracking](https://argo-cd.readthedocs.io/en/release-3.5/user-guide/resource_tracking/).

**Script deployment:**

```bash
bash scripts/demo.sh run tracking
bash scripts/demo.sh observe tracking
```

Or deploy manually and inspect:

```bash
oc apply -f rendered/tracking.yaml
argocd app wait demo-tracking --sync --health --timeout 180
oc get configmap demo-tracking-page -n demo-dev \
  -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/tracking-id}'
```

**Expected:** the tracking ID includes the Application and the resource's group/kind, namespace, and name. It is more specific than the application-instance label.

Copy the labels and tracking annotation to a ConfigMap with a different name:

```bash
oc get configmap demo-tracking-page -n demo-dev -o json |
  jq '{apiVersion:"v1",kind:"ConfigMap",metadata:{name:"demo-copied-metadata",namespace:"demo-dev",labels:(.metadata.labels // {}),annotations:(.metadata.annotations // {})},data:{message:"copied metadata"}}' |
  oc apply -f -
argocd app get demo-tracking --hard-refresh
```

**Expected:** Argo CD does not adopt or prune the copy as an owned resource, because the annotation refers to the original resource identity. In the resource tree the copy may appear as a non-self-referencing resource; it must not cause a prune operation. Delete the copy after observing it:

```bash
oc delete configmap demo-copied-metadata -n demo-dev
```

## 3. Notifications owned by the tenant

[Official docs: Tenant notifications](https://argo-cd.readthedocs.io/en/release-3.5/operator-manual/notifications/).

**Script deployment:**

```bash
bash scripts/demo.sh run notifications
bash scripts/demo.sh observe notifications
```

Or deploy manually and inspect:

```bash
oc apply -f rendered/notifications.yaml
oc rollout status deployment/demo-notification-sink -n demo-team --timeout=180s
argocd app wait demo-team/demo-notifications --sync --health --timeout 180
oc logs -n demo-team deployment/demo-notification-sink --tail=30
```

**Expected:** an HTTP POST log contains the Application name, `Succeeded`, and the synced revision. The notification settings, Secret, Application, and webhook receiver are all in `demo-team`. On OpenShift, rendering uses `NotificationsConfiguration/default-notifications-configuration`; the Operator generates the tenant ConfigMap from this CR. On Kubernetes, the bundle configures the ConfigMap directly. No Slack/email account is required. The receiver is a real HTTP sink, not a simulated notification.

If the initial notification arrived before the receiver was ready, make a new sync operation:

```bash
argocd app sync demo-team/demo-notifications
oc logs -n demo-team deployment/demo-notification-sink --tail=30
```

The trigger sends once per completed sync. To troubleshoot, inspect the notifications controller logs in the installation namespace, verify self-service notifications are enabled, and verify it can read the tenant ConfigMap and Secret. NetworkPolicies must allow the controller to reach the sink.

## 4. Image Updater: registry change to running Application

[Official docs: Image Updater](https://argocd-image-updater.readthedocs.io/en/stable/basics/update-strategies/#digest-update-to-the-most-recent-pushed-version-of-a-given-tag).

Complete [Image Updater setup](2-install.md#image-updater) first.

**Script deployment:**

```bash
bash scripts/demo.sh run image-updater
bash scripts/demo.sh observe image-updater
```

Or deploy manually and inspect:

```bash
oc explain imageupdater.spec.applicationRefs
oc apply --dry-run=server -f rendered/image-updater.yaml
oc apply -f rendered/image-updater.yaml
oc get imageupdaters -n "$ARGOCD_NAMESPACE" -w
oc get application demo-images -n "$ARGOCD_NAMESPACE" -o yaml
oc get deployment demo-images -n demo-dev -w
```

**Expected:** the chart initially uses `docker.io/moosestack/argocd-gitops-demo:latest`. Build and push that tag using the [UBI nginx image guide](https://github.com/MooseStack/argocd-gitops-demo/blob/main/apps/README.md#build-and-publish-the-ubi-nginx-image). The `digest` strategy resolves `latest` to its registry digest and writes a Helm tag override such as `latest@sha256:…` into the Application. Wait for that initial sync, then change an image input (for example, [container/index.html](https://github.com/MooseStack/argocd-gitops-demo/blob/main/container/index.html)), rebuild, and push the same `latest` tag again. The new digest changes the Deployment's image reference, triggering an automatic rollout after polling and sync. Changing only the page ConfigMap does not change the image digest. `forceUpdate: true` allows discovery even when the Application status has no image summary. This uses the default `argocd` write-back method without needing Git write permissions.

```bash
oc get application demo-images -n "$ARGOCD_NAMESPACE" -o jsonpath='{.spec.source.helm.parameters}'
oc get deployment demo-images -n demo-dev -o jsonpath='{.spec.template.spec.containers[0].image}'
```

If you use a different registry repository, update both the chart repository and ImageUpdater `imageName`. Registry throttling or missing platform variants should be resolved before presenting.

**Optional Git write-back:** configure Git credentials, edit the generated ImageUpdater to use:

```yaml
writeBackConfig:
  method: git
  gitConfig:
    branch: main  # Use your writable $REVISION branch
```

Apply the edited bundle. Omit `writeBackTarget` to use the default `.argocd-source-demo-images.yaml` file under the chart directory. Remove the `image.repository` / `image.tag` parameters left by the earlier `argocd` method; the chart's lower baseline then makes another update available. Observe the Git commit and its subsequent sync. Use the Image Updater controller's supported credentials for GitHub App write-back; confirm access in its logs. Direct Application parameters override Git parameter files. Keep Git write-back on a branch, not a commit SHA or tag.

This optional change is local generated configuration; preserve it separately if you re-render. For a hydration integration, point Image Updater at a supported hydrated Application's DRY source and use Git write-back to its chart values. A DRY-source commit then triggers the hydration/promotion workflow; updates written only into an ordinary Application do not demonstrate that integration.

## 5. Helm globs, Helm 4, UI filters, and the CLI

[Official docs: Helm values-file globs](https://argo-cd.readthedocs.io/en/release-3.5/user-guide/helm/#glob-patterns-in-value-files).

**Script deployment:**

```bash
bash scripts/demo.sh run helm
bash scripts/demo.sh observe helm
```

Or deploy manually and inspect:

```bash
oc apply -f rendered/helm.yaml
argocd app wait demo-helm --sync --health --timeout 180
oc get configmap demo-helm-page -n demo-dev -o yaml
```

**Expected:** the page shows `dev` and `Welcome to the dev environment`. Argo CD expands `values-d*.yaml` to load [values-dev.yaml](../apps/argocd-gitops-demo/values-dev.yaml) over shared defaults. Avoid `values-*.yaml`, which merges all environments.

Inspect Helm inside the repo-server pod. Set its name using `oc get pods -n "$ARGOCD_NAMESPACE"`:

```bash
oc exec -n "$ARGOCD_NAMESPACE" REPO_SERVER_POD -- helm version --short
argocd version
```

**Expected on the 3.5 target:** Helm 4 is bundled. The chart uses standard Helm templates and needs no `helm.version` override. The 1.19 target used Argo CD 3.1; the 1.21 target introduced Argo CD 3.4, including globs and the following CLI command.

In the Applications UI, filter operational status; add an annotation to the Application and filter by it using the annotation filter, then select **Clear Filters**:

```bash
oc annotate application demo-helm -n "$ARGOCD_NAMESPACE" demo.gitops/presenter=true --overwrite
```

For token-based automation, first log in using the matching CLI. The token is a credential; save it locally with restrictive permissions instead of displaying it during a presentation:

```bash
mkdir -p .demo-secrets
umask 077
argocd account session-token > .demo-secrets/session-token
ARGOCD_AUTH_TOKEN="$(cat .demo-secrets/session-token)" argocd app get demo-helm
```

On OpenShift, also show the supported Red Hat CLI download location. The token command retrieves the current session token; it does not mint a new long-lived service-account token.

## 6. Impersonation: an allowed sync and a denied sync

[Official docs: Sync impersonation](https://argo-cd.readthedocs.io/en/release-3.5/operator-manual/app-sync-using-impersonation/).

Complete [sync impersonation setup](2-install.md#sync-impersonation) before running this lab.

**Script deployment:**

```bash
bash scripts/demo.sh run impersonation
bash scripts/demo.sh observe impersonation
```

Or deploy manually and inspect:

```bash
oc apply -f rendered/impersonation.yaml
oc auth can-i create configmaps -n demo-isolation \
  --as=system:serviceaccount:demo-isolation:demo-syncer
oc auth can-i create serviceaccounts -n demo-isolation \
  --as=system:serviceaccount:demo-isolation:demo-syncer
argocd app sync demo-isolation
```

**Expected:** `yes`, `no`, and a successful ConfigMap sync. The controller can impersonate only `demo-syncer` in this namespace. The AppProject still limits source repositories, namespaces, and allowed kinds.

Change the Application path to request a ServiceAccount, which the AppProject permits but the impersonated account cannot create:

```bash
oc patch application demo-isolation -n "$ARGOCD_NAMESPACE" --type merge \
  -p '{"spec":{"source":{"path":"apps/forbidden"}}}'
argocd app get demo-isolation --hard-refresh
argocd app sync demo-isolation
```

**Expected failure:** Kubernetes denies creation of `should-be-denied` as `system:serviceaccount:demo-isolation:demo-syncer`. This verifies the tenant's Kubernetes RBAC boundary rather than an AppProject kind restriction. In 3.5, other application operations also use the impersonated identity. Try viewing events from the UI: this account deliberately has no `events` permission. Confirm the denial, then add only the required read permission if demonstrating successful event access. Impersonation does not replace AppProject restrictions.

Recover by reapplying the original bundle and syncing:

```bash
oc apply -f rendered/impersonation.yaml
argocd app sync demo-isolation
```

## 7. Source integrity: unsigned blocked, trusted signature accepted

[Official docs: Git signature verification](https://argo-cd.readthedocs.io/en/release-3.5/user-guide/source-integrity-git-gpg/).

Complete [source integrity setup](2-install.md#source-integrity) first. In the separate clone used below, export `SIGNING_KEY` to the same long key ID you configured.

Use a separate clone of your fork for this Git experiment so the working branch used for the other labs stays available. Start from a committed revision containing the workloads:

```bash
git switch -c demo-signed
git -c commit.gpgsign=false commit --allow-empty -m 'demo: unsigned source'
git push origin demo-signed
```

Back in this demo repository, deploy the lab with the script after preparing the unsigned branch:

```bash
bash scripts/demo.sh run integrity
bash scripts/demo.sh observe integrity
```

Or apply manually. Continue with the refresh and sync commands below for either deployment method:

```bash
oc apply -f rendered/integrity.yaml
argocd app get demo-verified --hard-refresh
argocd app sync demo-verified
```

**Expected failure:** source comparison/signature verification rejects the unsigned HEAD; no ConfigMap is deployed. The policy matches the exact source repository URL, trusts the selected key, and uses `head` mode. It uses `sourceIntegrity`, not the legacy `signatureKeys` field.

In the separate clone, sign a new commit and push:

```bash
git -c gpg.format=openpgp -c user.signingkey="$SIGNING_KEY" commit -S --allow-empty -m 'demo: trusted signed source'
git verify-commit HEAD
git push origin demo-signed
```

Then refresh and sync:

```bash
argocd app get demo-verified --hard-refresh
argocd app sync demo-verified
oc get configmap demo-settings -n demo-verified
```

**Expected:** the signed HEAD is accepted. An unsigned commit after it is blocked again. `head` verifies the target revision; use `strict` only when you intend to validate its ancestry as well. For a multi-source Application, each Git source must match its intended policy; unmatched repositories are not verified automatically.

## 8. Source Hydrator: review the rendered manifests in Git

[Official docs: Source Hydrator](https://argo-cd.readthedocs.io/en/release-3.5/user-guide/source-hydrator/).

Configure the [GitHub credentials](2-install.md#github-credentials), ensure the commit server is running, and initialize the branches on your fork. Create the six branches only after reviewing your Git remote and committing the demo sources. The loop preserves existing remote branches and never force-pushes:

```bash
git remote -v
(
  set -e
  git rev-parse --verify "$REVISION^{commit}" >/dev/null
  for environment in dev stage prod; do
    for suffix in '' '-next'; do
      branch="environment/$environment$suffix"
      if git ls-remote --exit-code --heads origin "refs/heads/$branch" >/dev/null 2>&1; then
        echo "Keeping existing $branch"
      else
        git push origin "$REVISION:refs/heads/$branch"
      fi
    done
  done
)
```

After initializing the branches, deploy with the script:

```bash
bash scripts/demo.sh run hydrator
bash scripts/demo.sh observe hydrator
```

Or deploy manually and inspect:

```bash
oc apply -f rendered/hydrator.yaml
oc get applications -n "$ARGOCD_NAMESPACE" -l demo.gitops/promotion=argocd-gitops-demo -w
```

**Show:** each Application's `sourceHydrator.drySource` reads the Helm chart from `$REVISION`. The `hydrateTo` branch is `environment/<env>-next`; `syncSource` reads `environment/<env>`. The output path is `rendered/argocd-gitops-demo` on those remote branches. This remote path contains only hydrated YAML; the local ignored `rendered/` directory is unrelated.

Inspect GitHub's preview branches: look for the generated manifest file and hydration metadata/notes. Compare preview against its active branch. You should see concrete Deployments, Services, ConfigMaps, image tags, and environment values. The active Application can initially report a missing path until the first preview is merged.

For hydration without Promoter, manually create and merge a PR from `environment/dev-next` into `environment/dev` on your fork. Dev syncs the rendered YAML. Do the equivalent for other environments when desired. This proves the boundary between rendering and deployment.

If branches do not update, check commit-server/repo-server/controller logs and the separate `repository-write` Secret. Adding Applications alone may not trigger another hydration for a previously processed DRY commit. After all Applications exist, push a new chart commit or an empty commit to `$REVISION`.

## 9. GitOps Promoter: health gates and a production PR

[Official docs: GitOps Promoter](https://github.com/argoproj-labs/gitops-promoter/blob/v0.35.0/docs/integrating-with-argocd/tutorial.md).

Complete the [Hydrator lab](#8-source-hydrator-review-the-rendered-manifests-in-git) and [Promoter setup](2-install.md#gitops-promoter) first.

Deploy the promotion resources with the script:

```bash
bash scripts/demo.sh run promoter
bash scripts/demo.sh observe promoter
```

Or apply manually and inspect:

```bash
oc apply --dry-run=server -f rendered/promoter.yaml
oc apply -f rendered/promoter.yaml
oc get promotionstrategies,changetransferpolicies,argocdcommitstatuses -n "$ARGOCD_NAMESPACE" -w
```

**Show:** `PromotionStrategy` lists dev, stage, and prod. `ArgoCDCommitStatus` selects the three hydrated Applications. Dev and stage merge automatically, subject to active health checks; production uses `autoMerge: false`. In GitHub, disable automatic deletion of the `environment/*-next` branches. Branch protections must allow the configured GitHub App's intended merges.

Change the chart message on `$REVISION`, commit, and push. Inspect preview branches and PRs. **Expected:** dev advances, becomes healthy, then stage advances. Production remains pending for manual review. Inspect and merge the production PR on GitHub; the production Application then syncs.

For a visible gate, push an invalid image tag, wait for dev's new revision to fail health, and verify stage stays at its previous revision. Restore the valid tag in Git to recover. Do not manually merge stage while demonstrating the health gate. Without webhooks, polling may take 5–15 minutes for the full cycle; check resource conditions and controller logs before assuming failure.

If using the OpenShift Promoter extension, show the promotion UI. For upstream with the optional dashboard installed, inspect `v1alpha1.view.promoter.argoproj.io` APIService availability before opening its dashboard.

## 10. OpenShift console, terminal, and webhook secrets

[Official docs: OpenShift GitOps](https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.22).

These Operator and console features require OpenShift GitOps. The upstream terminal equivalent was enabled in the Kubernetes installation; Operator-managed fields are configured through the ArgoCD CR.

**Script deployment:** deploy the starter labs to populate the console and provide the tracking pod for the terminal exercise:

```bash
bash scripts/demo.sh basic
bash scripts/demo.sh observe applicationsets
bash scripts/demo.sh observe tracking
```

There is no dedicated script shortcut for the optional Rollout, console plugin, web terminal permissions, or webhook Secret. Configure those with the manual steps below; Image Updater resources require [lab 4](#4-image-updater-registry-change-to-running-application).

**Console:** enable the installed GitOps console plugin through the OpenShift console's plugin settings. List plugin resource names with `oc get consoleplugins`; preserve other enabled plugins if editing `console.operator.openshift.io/cluster`. Refresh the browser when prompted. Inspect Applications, ApplicationSets, AppProjects, and ImageUpdater resources created by the previous labs. Show ApplicationSet details and progressive-sync steps. The Rollouts view is available when the Rollouts controller/CRDs and Rollout resources are installed; it is not exercised by the standard Deployment chart. Use the optional [Rollout example](https://github.com/MooseStack/argocd-gitops-demo/blob/main/install/optional/rollout.yaml) below if that controller is already installed:

```bash
oc get crd rollouts.argoproj.io
oc apply -f install/optional/rollout.yaml
oc get rollouts -n demo-dev
```

**Web terminal:**

```bash
oc explain argocd.spec.webTerminalEnabled --api-version=argoproj.io/v1beta1
oc patch argocd "$ARGOCD_INSTANCE" -n "$ARGOCD_NAMESPACE" --type merge \
  --patch-file rendered/install/web-terminal.yaml
```

The feature also requires Kubernetes `pods/exec` permission and Argo CD `exec, create` permission. The presenter admin account has Argo CD access, but verify the Kubernetes identity for your installation. The renderer configures the [terminal RBAC example](https://github.com/MooseStack/argocd-gitops-demo/blob/main/install/optional/terminal-rbac.yaml) for your platform and namespace. Apply it with `oc apply -f rendered/install/terminal-rbac.yaml`; it grants only demo-dev exec access. Open the `demo-tracking` pod in the Argo CD resource tree, select Terminal, run `id` and `cat /usr/share/nginx/html/index.html`, then exit. On 3.5 projects using impersonation, the mapped account also needs the relevant permissions; use the ordinary `demo` project for this terminal exercise.

**Declarative webhook secret:** save a random webhook token into `.demo-secrets/webhook-token` with owner-only permissions, then:

```bash
oc create secret generic demo-github-webhook -n "$ARGOCD_NAMESPACE" \
  --from-file=token=.demo-secrets/webhook-token
oc patch argocd "$ARGOCD_INSTANCE" -n "$ARGOCD_NAMESPACE" --type merge \
  -p '{"spec":{"webhookSecrets":{"github":{"webhookSecretRef":{"name":"demo-github-webhook","key":"token"}}}}}'
```

Verify that the Operator-generated shared Argo CD Secret has a `webhook.github.secret` entry without projecting the token on screen:

```bash
oc get secrets -n "$ARGOCD_NAMESPACE"
# Set SHARED_ARGOCD_SECRET to the shared Secret used by this instance, as listed above.
oc get secret "$SHARED_ARGOCD_SECRET" -n "$ARGOCD_NAMESPACE" -o json |
  jq -r '"GitHub webhook key present: \((.data // {}) | has("webhook.github.secret"))"'
```

Rotate the standalone Secret and verify the generated value changes using a digest/comparison, not by displaying the token. For an end-to-end webhook demonstration, configure the fork's GitHub webhook URL as the reachable Argo CD `/api/webhook` endpoint, use this same token, and send a push event. This is separate from GitOps Promoter's webhook receiver and credentials.

## Troubleshooting during a demo

```bash
bash scripts/demo.sh status
```

Open the affected Application in Argo CD and inspect **Conditions**, **Sync status**, and failing resources.

| Symptom | First check |
| --- | --- |
| `ImagePullBackOff` | Image exists, cluster can pull it, architecture matches; [image guide](https://github.com/MooseStack/argocd-gitops-demo/blob/main/apps/README.md#build-and-publish-the-ubi-nginx-image) |
| Local message change never appears | Commit pushed to the configured repo/branch? A Helm override may replace it. |
| No tenant apps | ApplicationSet conditions and tenant namespace permissions |
| RollingSync stops at dev | Dev must be healthy before stage can advance |
| Observation says resource not found | Check Application errors; sync may still be starting |
| No Route/Ingress hostname | Wait for sync or [configure exposure](https://github.com/MooseStack/argocd-gitops-demo/blob/main/apps/README.md#view-the-page) |
| URL does not resolve or connect | Check DNS and reachability of the cluster router/Ingress controller from your testing machine |
| No notification log | Wait for the sink, then sync the notification app again |
| Tenant Applications never appear | AppSet source namespace, AppProject sourceNamespaces, tenant RoleBindings, controller restarts |
| RollingSync waits indefinitely | First step's health, RollingSync enablement flag, ApplicationSet conditions |
| Image tag stays unchanged | Registry has a newer matching tag, registry auth/rate limits, image exported in Application status, controller logs |
| Signature still rejected after import | Repo-server keyring propagation, signing subkey/key ID, exact policy URL, hard refresh |
| Hydration creates no commit | Write Secret, commit server, writable branch, new DRY commit after creating Applications |
| Promotion is stuck | Application health for exact revision, branch protection, GitHub App permissions, reconcile polling |
| OpenShift CR field missing | Installed GitOps version and `oc explain`; do not apply unknown fields that the API may prune |
| Preview API differs from example | Installed CRD's served schema; upstream components and Red Hat bundles have separate versions |

[← Previous: Installation](2-install.md) · [Next: Cleanup →](4-cleanup.md) · [Documentation home](index.md)
