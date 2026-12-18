# Script shortcuts

Run from the repository root after reusing or installing Argo CD with the [installation guide](../docs/2-install.md). Use `--demo-prereqs` during setup or run `bash scripts/demo.sh run prereqs` once before the labs. The [walkthrough](../docs/3-walkthrough.md) explains each feature and its expected result.

## Commands

| Goal | Command | Result |
| --- | --- | --- |
| Log in to the CLI | `bash scripts/argocdlogin.sh` | Discovers the OpenShift Route, prompts for admin login, and verifies the connection. Use `--sso` for SSO, `--server HOST[:PORT]` for Kubernetes or a custom endpoint, and `--output DIR` for custom settings. |
| Prepare labs | `bash scripts/demo.sh run prereqs` | Creates shared namespaces, project, and permissions. |
| Prepare source integrity | `bash scripts/configure-integrity.sh` | Reuses or creates a local demo signing key, imports its public key through an admin CLI login, and renders the lab. Accepts render options; saves the key ID for later renders in the same output directory. |
| Deploy one feature | `bash scripts/demo.sh run tracking` | Applies only tracking. |
| Learn about a feature | `bash scripts/demo.sh explain tracking` | Prints purpose, prerequisites, and expected evidence; works offline. |
| Inspect a feature | `bash scripts/demo.sh observe tracking` | Reads current evidence; rerun while apps reconcile. |
| List choices | `bash scripts/demo.sh list` | Lists feature names and `prereqs`. |
| Inspect all apps | `bash scripts/demo.sh status` | Lists demo Applications, ApplicationSets, and projects. |
| Remove the demo | `bash scripts/cleanup.sh` | Previews removal; add `--yes` to execute. [Options](../docs/4-cleanup.md). |

Substitute another feature name for `tracking`. The optional labs use the same `run`, `observe`, `check`, `apply`, and `explain` commands:

| Lab | Prerequisites and result |
| --- | --- |
| `console` | OpenShift GitOps and starter labs. Enables `gitops-plugin`, preserving existing console plugins; refresh the console afterwards. |
| `rollout-canary` | Requires Rollouts controller/CRDs and demo prerequisites. Deploys `demo-rollout-canary` with approval pauses and HTTP analysis. See [lab 10a](../docs/3-walkthrough.md#10a-canary). |
| `rollout-bluegreen` | Same prerequisites. Deploys `demo-rollout-bluegreen` with preview HTTP analysis and manual traffic switching. See [lab 10b](../docs/3-walkthrough.md#10b-bluegreen). |
| `terminal` | Tracking lab and Argo CD `exec, create` permission. Enables the terminal and applies rendered Kubernetes exec RBAC in `demo-tracking`. |
| `webhook-secrets` | OpenShift GitOps and a token file at `.demo-secrets/webhook-token` with owner-only permissions. Creates or updates the standalone Secret and patches the ArgoCD reference. Observation reports key presence without printing credentials. |

Re-render existing output before running these labs. `basic` and `all` keep their existing lab selections; optional labs run individually. Console, terminal, and webhook settings use merge patches with server dry-runs; `check` validates without persisting changes. Webhook credentials are read from the token file into a temporary private directory and applied without a last-applied annotation.

Deploy commands run a server dry-run before applying each bundle and stop on errors. Prerequisites run in two phases: validate and apply namespaces, then validate and apply the remaining resources. This allows server admission checks to find newly created namespaces. If the second phase fails, namespaces remain and the command can be rerun. They return before app reconciliation finishes; inspect sync and health afterwards. Reapplying updates the same resources.

### Advanced commands

| Command | Purpose |
| --- | --- |
| `bash scripts/demo.sh check LAB` | Server dry-run of just that bundle. For `check prereqs`, namespaces must already exist; use `run prereqs` to create them. |
| `bash scripts/demo.sh apply LAB` | Apply only that bundle. |
| `bash scripts/demo.sh all` | Runs `basic` plus Image Updater and impersonation. Requires Image Updater; impersonation needs manual sync. Skips integrity, Hydrator, and Promoter; follow their [separate preparation](../docs/3-walkthrough.md). |

## Test the deployed page

```bash
bash scripts/demo.sh page
```

Uses `demo-dev` in namespace `demo-dev`: checks its OpenShift Route first, then its Ingress. Prints the deployed hostname and a `curl --fail --show-error` command with HTTP or HTTPS from the resource configuration. Open the URL or run that command; expect the page to show `dev` and your Git-managed message.

This only discovers the endpoint; run the printed command to test access. If no hostname is found, wait for sync or [configure a Route/Ingress](../apps/README.md#view-the-page). Your testing machine needs DNS resolution and network access to the cluster router/controller. Add `--output DIR` for custom rendered settings.

## Setup options

```bash
bash scripts/setup.sh --config demo.local.yaml \
  --with-notifications --with-image-updater --with-promoter --with-rollouts
```

Setup installs or reuses Argo CD and waits for controllers. The optional flags wait for Notifications and prepare Image Updater and Promoter, including serving certificates on OpenShift. These controllers can be installed before configuring GitHub credentials or a signing key. OpenShift base setup enables Notifications, Image Updater, and Source Hydrator through the selected ArgoCD resource. Add `--enable-impersonation` to explicitly change global impersonation on a reused instance; cleanup can restore its previous value.

Add `--with-rollouts` to install or reuse the Argo Rollouts controller and wait for readiness before the canary or blue/green labs. OpenShift uses a cluster-scoped `RolloutManager`; Kubernetes uses the pinned upstream installation. See [Rollouts setup](../docs/2-install.md#argo-rollouts). The flag also works with `install.sh PLATFORM OUTPUT --with-rollouts`.

On OpenShift, installation grants the current `oc whoami` user Argo CD `role:admin` and adds `preferred_username` to the RBAC scopes. Existing policy rules, scopes, and the default policy are preserved. Repeated setup does not duplicate the grant. Cleanup restores the saved configuration of a reused instance.

Add `--enable-openshift-console-plugin` on OpenShift to enable `gitops-plugin` in the web console. Existing console plugins are preserved; cleanup removes this plugin only if the installer enabled it. Refresh the console after setup. The flag works with setup or directly with `bash scripts/install.sh openshift rendered --enable-openshift-console-plugin`.

When both GitHub App IDs are configured, setup loads `.demo-secrets/github-app.pem` automatically. Use `--github-key FILE` for another location. It checks the IDs and key before cluster changes. App creation and signing-key selection are covered in the [installation guide](../docs/2-install.md).

Setup loads `demo.local.yaml` automatically when present. Missing repository/revision values are inferred from `origin` and the current branch; profile values and explicit flags take priority. Direct `render.sh` calls still start from their documented defaults, so keep durable settings in your profile.

## Configuration

Save settings in a profile based on [demo.example.yaml](../demo.example.yaml); keep credentials out. Re-render after configuration or lab source changes:

```bash
bash scripts/render.sh --config demo.local.yaml
```

Rendering runs locally and does not push Git changes. Each run starts with defaults; always pass your profile. Explicit flags override it (`bash scripts/render.sh --help`). Edit [lab sources](../labs) for durable changes; generated output is overwritten.

Setup remembers an automatically discovered instance in the output directory; explicit profile/CLI namespace settings override it. Pass `--output DIR` consistently to setup, render, demo, validation, and cleanup when using a custom folder. Use separate folders for different platforms. `KUBECTL` overrides the cluster CLI executable.

## Maintenance helpers

| Script | Purpose |
| --- | --- |
| [install-addons.sh](install-addons.sh) | Optional controller installation and readiness; invoked by installation, not a separate setup step. |
| [demo-extras.sh](demo-extras.sh) | Internal optional-lab commands invoked by `demo.sh`. |
| [install.sh](install.sh) | Platform installation internals; [installation notes](../install/README.md#existing-or-custom-installations). |
| [configure-github.sh](configure-github.sh) | Creates related GitHub credential Secrets from settings and a local private key; [instructions](../docs/2-install.md#github-credentials). |
| [validate.sh](validate.sh) | Checks rendered custom resources against pinned schemas; use `--download` once to cache schemas. |
| [yaml.sh](yaml.sh), [render.jq](render.jq), [namespace-install.sh](namespace-install.sh), [schema.jq](schema.jq) | Internal parsing, substitution, namespace, and schema helpers. No extra demo steps. |

Local checks: `bash tests/test-demo.sh`, `bash tests/test-demo-extras.sh`, `bash tests/test-rollouts.sh` (also requires Python 3 and a localhost test socket), `bash tests/test-setup.sh`, `bash tests/test-integrity.sh`, and `bash tests/test-cleanup.sh`.
