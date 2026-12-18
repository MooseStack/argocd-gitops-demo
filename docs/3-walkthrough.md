---
title: Feature walkthrough
---

# Lab walkthrough

Complete [installation](2-install.md). Allow 45–60 minutes plus polling. Environments share one cluster; only Hydrator → Promoter requires lab ordering.

Workloads use separate namespaces so experiments in one lab do not share an environment with another:

| Lab | Workload namespace(s) |
| --- | --- |
| 1. ApplicationSets | `demo-dev`, `demo-stage`, `demo-prod` |
| 2. Tracking | `demo-tracking` |
| 3. Notifications | `demo-notifications` (including the HTTP sink) |
| 4. Image Updater | `demo-image-updater` |
| 5. Helm | `demo-helm` |
| 6. Impersonation | `demo-isolation` |
| 7. Source integrity | `demo-verified` |
| 8–9. Hydrator and Promoter | `demo-hydrated-dev`, `demo-hydrated-stage`, `demo-hydrated-prod` |
| 10a. Canary | `demo-rollout-canary` |
| 10b. Blue/green | `demo-rollout-bluegreen` |
| 11. Web terminal | `demo-tracking` (reuses the tracking lab) |
| 12. OpenShift console (OpenShift only) | Inspects resources from the other labs |
| 13. Webhook secrets (OpenShift only) | Argo CD namespace (no workload) |

Argo CD controllers, AppProjects, Promoter resources, and webhook credentials stay in the Argo CD namespace. Tenant Applications and the ApplicationSet stay in `demo-team`; the Image Updater `Application` and `ImageUpdater` stay with their workload in `demo-image-updater`. The notification Application, settings, sink, and workloads live together in `demo-notifications`. Hydrator and Promoter share workloads because they demonstrate one promotion workflow. Namespaces separate resources; they do not impose network isolation.

After updating an existing demo, refresh the generated bundles before applying prerequisites or labs. The demo helper applies existing rendered files; it does not regenerate them. Reuse the saved settings to preserve the repository, revision, and Argo CD target:

```bash
bash scripts/render.sh --config rendered/settings.json --output rendered
bash scripts/demo.sh run prereqs
bash scripts/demo.sh run image-updater
bash scripts/demo.sh observe image-updater
```

If observation reports `namespaces "demo-image-updater" not found` and prerequisites list only the original six namespaces, the bundles are stale. The refreshed prerequisites include `demo-image-updater`, and the Image Updater Application targets it. Reapply other affected labs after refreshing prerequisites.

For Hydrator, generate and promote fresh rendered manifests so Git contains the new destination namespaces. Inspect and remove old workloads from their former namespaces after verifying the new deployments.

Prerequisites validate and create namespaces first, then validate and apply the project, service accounts, and RBAC. Namespace creation is a separate apply because server dry-run does not persist namespaces for subsequent resources. If a later check fails, the namespaces remain; fix the error and rerun the command. `check prereqs` stays read-only and requires the namespaces to exist already.

Run prerequisites once, then the starter labs. Skip the first command if you used `--demo-prereqs` during setup:

```bash
bash scripts/demo.sh run prereqs
bash scripts/demo.sh basic
bash scripts/demo.sh observe applicationsets
bash scripts/demo.sh page
```

For individual labs, use `run LAB` and `observe LAB`. See the [script reference](../scripts/README.md).

Commands use `oc` (`kubectl` on Kubernetes) and an Argo CD admin login. Tenant app IDs include the namespace, e.g. `demo-team/demo-dev`. For custom output, replace `rendered` and pass `--output DIR` to scripts.

Load the variables used by the exercises:

```bash
export ARGOCD_NAMESPACE="$(jq -r .namespace rendered/settings.json)"
export ARGOCD_INSTANCE="$(jq -r .instance rendered/settings.json)"
export REPO_URL="$(jq -r .repo_url rendered/settings.json)"
export REVISION="$(jq -r .revision rendered/settings.json)"
```

### Connect the Argo CD CLI

Log in separately from the web UI and `oc`. The [helper](../scripts/argocdlogin.sh) discovers the OpenShift Route and prompts for your password:

```bash
bash scripts/argocdlogin.sh
```

Options: `--sso`, `--server HOST[:PORT]` (Kubernetes/custom endpoint), `--output DIR`, `--insecure` (trusted lab with an untrusted certificate). Unset stale `ARGOCD_SERVER` values.

## Choose a route

| Route | Steps | Extra setup |
| --- | --- | --- |
| Basic demo | [1. ApplicationSets](#1-applicationsets-in-a-tenant-namespace-and-rollingsync), [2. Tracking](#2-annotation-tracking-and-copied-metadata), [3. Notifications](#3-notifications-owned-by-the-tenant), [5. Helm and CLI](#5-helm-values-ui-filters-and-the-cli) | Completed installation and CLI login |
| Image automation | [4. Image Updater](#4-image-updater-registry-change-to-running-application) | [Image Updater setup](2-install.md#image-updater) and registry access |
| Access and trust | [6. Impersonation](#6-impersonation-an-allowed-sync-and-a-denied-sync), [7. Source integrity](#7-source-integrity-unsigned-blocked-trusted-signature-accepted) | GnuPG signing key for step 7 |
| Git promotion | [8. Hydrator](#8-source-hydrator-review-the-rendered-manifests-in-git), then [9. Promoter](#9-gitops-promoter-health-gates-and-a-production-pr) | [GitHub credentials](2-install.md#github-credentials), commit server, [Promoter setup](2-install.md#gitops-promoter) |
| Progressive delivery | [10. Argo Rollouts](#10-argo-rollouts) | [Rollouts setup](2-install.md#argo-rollouts) and demo prerequisites |
| Pod access | [11. Web terminal](#11-web-terminal) | Tracking lab and terminal permissions |

### OpenShift-only routes

| Route | Steps | Extra setup |
| --- | --- | --- |
| OpenShift console | [12. Console](#12-openshift-console) | OpenShift GitOps and starter labs |
| Webhook configuration | [13. Declarative webhook secrets](#13-declarative-webhook-secrets) | OpenShift GitOps; reachable Argo CD endpoint for delivery testing |

Only marked failures and failure experiments are intentional. Recover before continuing.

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

**Show:** the list generator creates apps in `demo-team`, permitted by AppProject `sourceNamespaces`. RollingSync orders updates: dev → stage → prod.

Apps merge shared defaults with [dev](../apps/argocd-gitops-demo/values-dev.yaml), [stage](../apps/argocd-gitops-demo/values-stage.yaml), or [prod](../apps/argocd-gitops-demo/values-prod.yaml) overrides. Commit and push message edits to update an environment.

Wait for all apps to be Healthy/Synced; inspect the rolling steps.

**Change:** set `replicaCount: 2` in [shared values](../apps/argocd-gitops-demo/values.yaml), commit, and push. Expect dev → stage → prod. An invalid shared image tag holds later steps until restored. Use a dedicated branch for this failure experiment.

```bash
oc get applicationset demo-environments -n demo-team -o yaml
bash scripts/demo.sh page
```

Open the printed URL or run its `curl` command. Missing hostname? Wait for sync or [configure exposure](../apps/README.md#view-the-page).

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
oc get configmap demo-tracking-page -n demo-tracking \
  -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/tracking-id}'
```

**Expected:** the tracking ID includes the Application and the resource's group/kind, namespace, and name. It is more specific than the application-instance label.

Copy the labels and tracking annotation to a ConfigMap with a different name:

```bash
oc get configmap demo-tracking-page -n demo-tracking -o json |
  jq '{apiVersion:"v1",kind:"ConfigMap",metadata:{name:"demo-copied-metadata",namespace:"demo-tracking",labels:(.metadata.labels // {}),annotations:(.metadata.annotations // {})},data:{message:"copied metadata"}}' |
  oc apply -f -
argocd app get demo-tracking --hard-refresh
```

**Expected:** the annotation identifies the original, so Argo CD neither adopts nor prunes the copy. It may appear as non-self-referencing in the tree. Delete it afterward:

```bash
oc delete configmap demo-copied-metadata -n demo-tracking
```

## 3. Notifications owned by the tenant

When upgrading an existing demo that used `demo-team`, rerun setup and prerequisites to grant access to the new Application namespace. Remove the old Application without cascading deletion before deploying the updated lab, so two Applications do not manage the same workloads:

```bash
bash scripts/setup.sh --config rendered/settings.json --output rendered
bash scripts/demo.sh run prereqs
argocd app delete demo-team/demo-notifications --cascade=false --yes
```

Skip the deletion on a fresh installation. After verifying delivery from the new Application, the old demo notification configuration and empty notification Secret in `demo-team` can be removed.

[Official docs: Tenant notifications](https://argo-cd.readthedocs.io/en/release-3.5/operator-manual/notifications/).

**Script deployment:**

```bash
bash scripts/demo.sh run notifications
bash scripts/demo.sh observe notifications
```

Or deploy manually and inspect:

```bash
oc apply -f rendered/notifications.yaml
oc rollout status deployment/demo-notification-sink -n demo-notifications --timeout=180s
argocd app wait demo-notifications/demo-notifications --sync --health --timeout 180
oc logs -n demo-notifications deployment/demo-notification-sink --tail=30
```

**Expected:** each completed sync sends the app name, `Succeeded`, and revision to the HTTP sink and [ntfy](https://ntfy.sh/argocd-gitops-demo). Subscribe before syncing. The topic is public; change the ntfy template's topic for a separate demo.

Test ntfy from your machine:

```bash
curl --fail --show-error -d "Hi" https://ntfy.sh/argocd-gitops-demo
```

**Expected:** a JSON receipt and `Hi` for subscribers. Sync the app to test controller delivery.

The Application, tenant notification settings, Secret, sink, and app workloads all live in `demo-notifications`. OpenShift uses `NotificationsConfiguration/default-notifications-configuration` to generate the tenant ConfigMap; Kubernetes configures it directly. No Slack/email account needed.

If the sink missed startup delivery, sync again:

```bash
argocd app sync demo-notifications/demo-notifications
oc logs -n demo-notifications deployment/demo-notification-sink --tail=30
```

Missing delivery? Check controller logs, self-service enablement, and tenant ConfigMap/Secret access. Allow controller traffic to the sink, DNS, and `ntfy.sh:443`.

## 4. Image Updater: registry change to running Application

Complete [Image Updater setup](2-install.md#image-updater), then deploy:

```bash
bash scripts/demo.sh run image-updater
bash scripts/demo.sh observe image-updater
```

[Build and push the demo image](../apps/README.md#build-and-publish-the-ubi-nginx-image), wait for sync, then edit [container/index.html](../container/index.html), rebuild, and push `latest` again.

**Expected:** Image Updater detects the new digest, sets an Application Helm override (`latest@sha256:…`), and triggers a rollout. ConfigMap edits alone do not change the image digest. The default `argocd` write-back needs no Git write access.

The Application, ImageUpdater, and workload all live in `demo-image-updater`.

Verify the override and deployed image:

```bash
oc get application image-updater -n demo-image-updater -o jsonpath='{.spec.source.helm.parameters}'
oc get deployment image-updater -n demo-image-updater -o jsonpath='{.spec.template.spec.containers[0].image}'
```

**Optional Git write-back:** configure Git credentials and update `writeBackConfig` in the [source manifest](../labs/image-updater.yaml):

```yaml
writeBackConfig:
  method: git
  gitConfig:
    branch: main  # Use your writable revision branch
```

Re-render and apply. Updates are committed to an `.argocd-source-*.yaml` file under the chart. Remove existing `image.repository` / `image.tag` Application parameters so they do not override Git values.

See the [Image Updater docs](https://argocd-image-updater.readthedocs.io/en/stable/basics/update-strategies/#digest-update-to-the-most-recent-pushed-version-of-a-given-tag) for details.

## 5. Helm values, UI filters, and the CLI

[Official docs: Helm values-file globs](https://argo-cd.readthedocs.io/en/release-3.5/user-guide/helm/#glob-patterns-in-value-files).

1. **Deploy and check the values:**

   ```bash
   bash scripts/demo.sh run helm
   bash scripts/demo.sh observe helm
   oc get configmap demo-helm-page -n demo-helm -o yaml
   ```

   Expect `dev` and `Welcome to the dev environment`. The `values-d*.yaml` pattern loads the [dev values](../apps/argocd-gitops-demo/values-dev.yaml).

2. **Try UI filters:** add this annotation, then open **Applications** and filter by operational status or `demo.gitops/presenter=true`. Select **Clear Filters** when done.

   ```bash
   oc annotate application demo-helm -n "$ARGOCD_NAMESPACE" demo.gitops/presenter=true --overwrite
   ```

3. **Try the CLI:** after [logging in](#connect-the-argo-cd-cli), use your current session token to read the app:

   ```bash
   ARGOCD_AUTH_TOKEN="$(argocd account session-token)" argocd app get demo-helm
   ```

4. Go into the argocd server pod to confirm `helm` is using version `4`


## 6. Impersonation: an allowed sync and a denied sync

[Official docs: Sync impersonation](https://argo-cd.readthedocs.io/en/release-3.5/operator-manual/app-sync-using-impersonation/).

Complete [sync impersonation setup](2-install.md#sync-impersonation) before running this lab.

**Script deployment:**

```bash
bash scripts/demo.sh run impersonation
bash scripts/demo.sh observe impersonation
```

The observe command labels each permission result:

```text
Permissions for demo-syncer in namespace demo-isolation:
  Create ConfigMaps: yes
  Create Deployments: no
```

Or deploy manually and inspect:

```bash
oc apply -f rendered/impersonation.yaml
oc auth can-i create configmaps -n demo-isolation \
  --as=system:serviceaccount:demo-isolation:demo-syncer
oc auth can-i create deployments.apps -n demo-isolation \
  --as=system:serviceaccount:demo-isolation:demo-syncer
argocd app sync demo-isolation
```

**Expected:** ConfigMap creation is allowed (`yes`), Deployment creation is denied (`no`), and the ConfigMap sync succeeds. The controller impersonates only `demo-syncer` here; AppProject restrictions still apply.

Try deploying the existing app chart. Its Deployment and Service are allowed by the AppProject but denied by the account. Disable Route and Ingress so the request stays within the project's allowed resource types on either platform:

```bash
oc patch application demo-isolation -n "$ARGOCD_NAMESPACE" --type merge \
  -p '{"spec":{"source":{"path":"apps/argocd-gitops-demo","helm":{"valuesObject":{"route":{"enabled":false},"ingress":{"enabled":false}}}}}}'
argocd app get demo-isolation --hard-refresh
argocd app sync demo-isolation
```

**Expected failure:** Kubernetes denies access to Deployments (and Services) as `system:serviceaccount:demo-isolation:demo-syncer`, proving the RBAC boundary. The chart's Deployment is named `demo-isolation`. The denial may occur while reading resources before creation because the account also lacks read permission for those types. In 3.5, other operations also impersonate: viewing UI events should fail because the account lacks `events` permission. Add read access only if demonstrating recovery.

Recover by reapplying the original bundle, clearing the Helm override, and syncing:

```bash
oc apply -f rendered/impersonation.yaml
oc patch application demo-isolation -n "$ARGOCD_NAMESPACE" --type merge \
  -p '{"spec":{"source":{"helm":null}}}'
argocd app sync demo-isolation
```

## 7. Source integrity: unsigned blocked, trusted signature accepted

[Official docs: Git signature verification](https://argo-cd.readthedocs.io/en/release-3.5/user-guide/source-integrity-git-gpg/).

Complete [source integrity setup](2-install.md#source-integrity). Start from a committed revision containing the workloads:

```bash
git switch -c demo-signed
git -c commit.gpgsign=false commit --allow-empty -m 'demo: unsigned source'
git push origin demo-signed
```

Deploy:

```bash
git switch main
bash scripts/demo.sh run integrity
bash scripts/demo.sh observe integrity
```

Or apply manually; refresh and sync with either method:

```bash
oc apply -f rendered/integrity.yaml
argocd app get demo-verified --hard-refresh
argocd app sync demo-verified
```

**Expected failure:** unsigned HEAD is rejected; no ConfigMap deploys. The `sourceIntegrity` policy matches the exact repository URL and trusted key in `head` mode.

Sign a new commit and push (adjust `rendered` if using a custom output directory):

```bash
git switch demo-signed
git -c gpg.format=openpgp -c user.signingkey="$(cat rendered/.integrity-key-id)" commit -S --allow-empty -m 'demo: trusted signed source'
git verify-commit HEAD
git push origin demo-signed
```

Then refresh and sync:

```bash
argocd app get demo-verified --hard-refresh
argocd app sync demo-verified
oc get configmap demo-settings -n demo-verified
```

**Expected:** signed HEAD passes; a later unsigned commit fails. `head` checks the target revision; `strict` also checks ancestry. Each Git source needs a matching policy; unmatched repositories are unverified.

## 8. Source Hydrator: review the rendered manifests in Git

[Official docs: Source Hydrator](https://argo-cd.readthedocs.io/en/release-3.5/user-guide/source-hydrator/).

Configure [GitHub credentials](2-install.md#github-credentials) and start the commit server. Commit demo sources and review your remote before creating the six branches. Existing branches are preserved:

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

**Show:** `sourceHydrator.drySource` reads the chart at `$REVISION`; `hydrateTo` writes `environment/<env>-next`; `syncSource` reads `environment/<env>`. Remote output is hydrated YAML under `rendered/argocd-gitops-demo`, separate from local `rendered/`.

Compare preview and active branches in GitHub. Inspect generated manifests, image tags, environment values, and hydration metadata/notes. A missing active path is expected until the first preview merges.

Without Promoter, merge a PR from `environment/dev-next` into `environment/dev` to deploy. Repeat for other environments as needed.

If branches stall, check commit-server/repo-server/controller logs and `repository-write` credentials. After creating all Applications, push a chart or empty commit to `$REVISION`; an already-processed DRY commit may not hydrate again.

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

**Show:** `PromotionStrategy` defines dev/stage/prod; `ArgoCDCommitStatus` selects their hydrated apps. Health gates automatic dev/stage merges; prod uses `autoMerge: false`. Disable automatic deletion of `environment/*-next` branches and permit GitHub App merges in branch protections.

Commit and push a chart message change to `$REVISION`. **Expected:** dev advances and becomes healthy, then stage advances. Review and merge the production PR to sync prod.

**Failure experiment:** push an invalid image tag; dev fails health and stage stays unchanged. Restore the tag in Git. Do not manually merge stage. Without webhooks, allow 5–15 minutes; inspect conditions and controller logs if stalled.

Show the OpenShift promotion UI, or the optional upstream dashboard after checking `v1alpha1.view.promoter.argoproj.io` APIService availability.

## 10. Argo Rollouts

[Official docs: Canary](https://argo-rollouts.readthedocs.io/en/stable/features/canary/), [blue/green](https://argo-rollouts.readthedocs.io/en/stable/features/bluegreen/), and [analysis](https://argo-rollouts.readthedocs.io/en/stable/features/analysis/). Complete [Rollouts setup](2-install.md#argo-rollouts) with `bash scripts/setup.sh --config demo.local.yaml --with-rollouts` first; it installs or reuses the controller and waits for readiness. The GitOps Operator providing CRDs alone is insufficient. Install the [Rollouts CLI plugin](https://argo-rollouts.readthedocs.io/en/stable/installation/#kubectl-plugin-installation) for promotion and watch commands.

Each lab has its own Helm chart, Application, namespace, and labeled page. Initial deployment skips promotion gates; wait until Healthy before changing `version`.

### 10a. Canary

```bash
bash scripts/demo.sh run rollout-canary
bash scripts/demo.sh observe rollout-canary
```

Or apply manually: `oc apply -f rendered/rollout-canary.yaml`.

**Show:** the [canary chart](../apps/rollout-canary/) displays **Canary**. Updates follow 25% → approval → HTTP check → 50% → 30-second pause → HTTP check → 100%. Percentages are approximate without a traffic router.

**Open:** use the Route shown by observation. For Kubernetes, enable Ingress and set a unique hostname in [canary values](../apps/rollout-canary/values.yaml); commit, push, and sync.

**Change:** set `version: v2` in those values, commit, push, and sync:

```bash
argocd app get demo-rollout-canary --hard-refresh
argocd app sync demo-rollout-canary
kubectl argo rollouts get rollout demo-rollout-canary -n demo-rollout-canary --watch
```

At the 25% pause, exit the watch and approve:

```bash
kubectl argo rollouts promote demo-rollout-canary -n demo-rollout-canary
bash scripts/demo.sh observe rollout-canary
```

**Expected:** HTTP 200 checks pass and the release advances. Observation shows pod versions and stable/canary Service selectors.

**Failure:** after `v2` is Healthy, set `version: v3` and `analysis.path: missing.html`, commit, push, sync, and approve again. HTTP 404 fails analysis and aborts before 50%.

**Recover:** restore `version: v2` and `analysis.path: index.html` in Git, commit, push, and sync.

### 10b. Blue/green

```bash
bash scripts/demo.sh run rollout-bluegreen
bash scripts/demo.sh observe rollout-bluegreen
```

Or apply manually: `oc apply -f rendered/rollout-bluegreen.yaml`.

**Show:** the [blue/green chart](../apps/rollout-bluegreen/) displays **Blue/Green**. The active Service keeps serving the current version while the preview Service selects the candidate. HTTP analysis checks preview before manual promotion switches active traffic; old pods scale down after the controller's default delay.

**Open:** use the Route shown by observation. For Kubernetes, enable Ingress with a different hostname in [blue/green values](../apps/rollout-bluegreen/values.yaml); commit, push, and sync. The Route/Ingress targets the active Service. To inspect preview locally, run `oc port-forward -n demo-rollout-bluegreen service/demo-rollout-bluegreen-preview 8081:8080` and open <http://localhost:8081>.

**Change:** set `version: v2` in blue/green values, commit, push, and sync:

```bash
argocd app get demo-rollout-bluegreen --hard-refresh
argocd app sync demo-rollout-bluegreen
kubectl argo rollouts get rollout demo-rollout-bluegreen -n demo-rollout-bluegreen --watch
```

Wait for successful preview analysis and the approval pause, then exit the watch and promote:

```bash
kubectl argo rollouts promote demo-rollout-bluegreen -n demo-rollout-bluegreen
bash scripts/demo.sh observe rollout-bluegreen
```

**Expected:** the active Service switches to `v2` together. Inspect Service selectors and pod version labels to compare active and preview.

**Failure:** after `v2` is Healthy, set `version: v3` and `analysis.path: missing.html`, commit, push, and sync. Preview HTTP 404 aborts the release; active traffic stays on `v2`.

**Recover:** restore `version: v2` and `analysis.path: index.html` in Git, commit, push, and sync.

When migrating from the former `rollouts` lab, verify both new apps first, then delete the old `demo-rollouts` Application with cascading deletion and remove its namespace. Re-render and reapply prerequisites as described above.

## 11. Web terminal

[Official docs: Web-based terminal](https://argo-cd.readthedocs.io/en/release-3.5/operator-manual/web_based_terminal/).

Complete the [tracking lab](#2-annotation-tracking-and-copied-metadata) for its terminal pod. Requires Kubernetes `pods/exec` and Argo CD `exec, create`; the rendered RBAC example grants Kubernetes access to the selected controller and server accounts. Impersonated accounts also need these permissions.

**Script deployment:**

```bash
bash scripts/demo.sh run terminal
bash scripts/demo.sh observe terminal
```

Or configure manually and inspect. On OpenShift GitOps, configure the terminal through the ArgoCD CR. The Kubernetes installation already enables its terminal equivalent; skip the CR patch there:

```bash
oc explain argocd.spec.webTerminalEnabled --api-version=argoproj.io/v1beta1
oc patch argocd "$ARGOCD_INSTANCE" -n "$ARGOCD_NAMESPACE" --type merge \
  --patch-file rendered/install/web-terminal.yaml
```

Apply the rendered [RBAC example](../install/optional/terminal-rbac.yaml) and inspect:

```bash
oc apply -f rendered/install/terminal-rbac.yaml
oc get role,rolebinding demo-terminal -n demo-tracking
oc get pods -n demo-tracking
```

**Show:** in the `demo` project, open the `demo-tracking` pod's Terminal, run `id` and `cat /usr/share/nginx/html/index.html`, then exit.

**Expected:** the terminal opens and displays the container identity and tracking page HTML.

## OpenShift only

These labs require OpenShift GitOps. Kubernetes users can skip this section.

### 12. OpenShift console

[Official docs: OpenShift GitOps](https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.22).

Requires OpenShift GitOps. Prepare console resources with `bash scripts/demo.sh basic` first.

**Script deployment:**

```bash
bash scripts/demo.sh run console
bash scripts/demo.sh observe console
```

Or configure manually and inspect:

Enable the GitOps plugin in console settings (`oc get consoleplugins` lists names); preserve other plugins when editing `console.operator.openshift.io/cluster`. Refresh the console.

**Expected:** `gitops-plugin` appears in the enabled console plugins. Refresh the console after either deployment method.

**Show:** inspect apps, ApplicationSets, projects, and progressive-sync steps. To inspect ImageUpdaters, complete [lab 4](#4-image-updater-registry-change-to-running-application) first. To inspect Rollouts, complete [lab 10](#10-argo-rollouts).

### 13. Declarative webhook secrets

[Official docs: OpenShift GitOps](https://docs.redhat.com/en/documentation/red_hat_openshift_gitops/1.22).

Requires OpenShift GitOps; configure webhook credentials through the ArgoCD CR. Save a random webhook token into `.demo-secrets/webhook-token` with owner-only permissions before either deployment method.

**Script deployment:**

```bash
bash scripts/demo.sh run webhook-secrets
bash scripts/demo.sh observe webhook-secrets
```

Or configure manually and inspect:

```bash
oc create secret generic demo-github-webhook -n "$ARGOCD_NAMESPACE" \
  --from-file=token=.demo-secrets/webhook-token
oc patch argocd "$ARGOCD_INSTANCE" -n "$ARGOCD_NAMESPACE" --type merge \
  -p '{"spec":{"webhookSecrets":{"github":{"webhookSecretRef":{"name":"demo-github-webhook","key":"token"}}}}}'
```

Check the Operator-generated shared Secret for `webhook.github.secret` without displaying its value:

```bash
oc get secrets -n "$ARGOCD_NAMESPACE"
# Set SHARED_ARGOCD_SECRET to the shared Secret used by this instance, as listed above.
oc get secret "$SHARED_ARGOCD_SECRET" -n "$ARGOCD_NAMESPACE" -o json |
  jq -r '"GitHub webhook key present: \((.data // {}) | has("webhook.github.secret"))"'
```

**Expected:** the standalone Secret contains `token`, and the Operator-generated shared Secret contains `webhook.github.secret`.

**Change:** rotate the token file and rerun `run webhook-secrets` (or update the standalone Secret manually), then compare generated-value digests. To test delivery, configure the fork's GitHub webhook with the reachable Argo CD `/api/webhook` URL and this token, then push. Promoter uses separate webhook credentials and a separate receiver.

## Troubleshooting during a demo

```bash
bash scripts/demo.sh status
```

Open the affected Application in Argo CD and inspect **Conditions**, **Sync status**, and failing resources.

| Symptom | First check |
| --- | --- |
| `Argo CD server address unspecified` | [Connect the CLI](#connect-the-argo-cd-cli) in the current shell/user account, then retry the command |
| CLI login times out | Rerun the updated login helper (skips TLS detection); if it still fails, check the printed endpoint's DNS and reachability |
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
| Rollout stays Progressing with no status, ReplicaSets, or pods | Missing Rollouts controller; rerun setup with `--with-rollouts` ([setup](2-install.md#argo-rollouts)) |
| Preview API differs from example | Installed CRD's served schema; upstream components and Red Hat bundles have separate versions |

[← Previous: Installation](2-install.md) · [Next: Cleanup →](4-cleanup.md) · [Documentation home](index.md)
