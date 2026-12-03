# Argo CD / OpenShift GitOps demo

Learn Argo CD features on **one cluster**, with dev, stage, and prod in separate namespaces. The main path uses **OpenShift GitOps 1.22**. An upstream **Argo CD 3.5.0** installation on Kubernetes is also supported.

Start with ApplicationSets, then choose the labs you want to show. Hydration and promotion need extra GitHub credentials; the basic labs work with a public fork.

The default Argo CD namespace is `openshift-gitops` on OpenShift and `argocd` on Kubernetes. The renderer selects it from the platform; `--namespace` or the profile can override it.

## Start here

1. Fork and clone this repository. Commit and push the demo files to your fork, including any folder changes: Argo CD reads them from Git.
2. Follow [installation](docs/install.md) to check prerequisites, render your settings, and install Argo CD.
3. Follow the [walkthrough](docs/walkthrough.md). Allow 45–60 minutes for the full demo.
4. Follow [cleanup](docs/cleanup.md) when finished.

Run all commands from the repository root. You need Git, Bash 4+, Helm, jq, curl, and `oc` (or `kubectl` for Kubernetes). The walkthrough also uses the Argo CD CLI. Rendering and local tests do not need a cluster.

## Understand the folders

```text
apps/        Sources Argo CD deploys: the Helm app and two small YAML examples
labs/        One editable YAML file per feature lab
install/     Platform setup, Argo CD configuration, and optional examples
docs/        Installation, walkthrough, cleanup, and feature references
scripts/     Helpers for configuration, installation, credentials, and validation
tests/       Local checks for rendering and demo behavior
rendered/    Generated files for your settings (ignored by Git)
```

The flow is: **edit sources → render your settings → review YAML → apply a lab**. Argo CD then reads the application sources from your fork.

For repeatable demo sessions, copy [demo.example.yaml](demo.example.yaml) to `demo.local.yaml`, set your fork URL and platform, then use the short commands:

```bash
cp demo.example.yaml demo.local.yaml
# Edit demo.local.yaml before rendering.
bash scripts/render.sh --config demo.local.yaml
# Follow installation below before applying labs.
bash scripts/demo.sh list
bash scripts/demo.sh apply applicationsets
bash scripts/demo.sh status
```

The local profile is ignored by Git. `apply` runs a server dry-run first and stops if it fails; `check LAB` runs only the dry-run. The helper selects `oc` or `kubectl` from your rendered settings and prints the current context.

| What you want to do | Where to go |
| --- | --- |
| Change the page, image, or Helm values | [apps/](apps/README.md) |
| Change or choose a feature lab | [labs/](labs/README.md) |
| Understand platform setup files | [install/](install/README.md) |
| Find a helper command or understand rendering | [scripts/](scripts/README.md) |
| Check release milestones and component versions | [Feature coverage](docs/features.md) and [references](docs/references.md) |

## Configure and review locally

Argo CD does not require this renderer. It saves you from replacing your fork URL, branch, namespace, service-account names, and optional GitHub/GPG settings throughout the manifests. It also handles the differences between OpenShift and upstream Kubernetes. Keep the YAML sources readable; use this one local step to configure them consistently.

Set your fork URL and branch, then generate the demo bundles:

```bash
export REPO_URL=https://github.com/moosestack/argocd-gitops-demo.git
export REVISION=main
bash scripts/render.sh --repo-url "$REPO_URL" --revision "$REVISION"
```

OpenShift is the default. This creates `rendered/settings.json`, one file per lab such as `rendered/applicationsets.yaml`, and platform configuration in `rendered/install/`. These files are local; keep durable edits in [labs/](labs), [install/](install), or [apps/](apps), then render again. Each render starts from defaults, then loads `--config` if supplied, then applies CLI overrides. Repeat the profile option or all custom flags on subsequent renders.

After completing [installation](docs/install.md), check and apply the first lab:

```bash
oc apply --dry-run=server -f rendered/applicationsets.yaml
oc apply -f rendered/applicationsets.yaml
```

`--dry-run=server` contacts the cluster for validation. On upstream Kubernetes, replace `oc` with `kubectl`. The installer already applies the shared `core` lab. Each later lab is applied explicitly.

## Check changes locally

```bash
bash tests/test-demo.sh             # Both platforms and Helm lint
bash scripts/validate.sh --download # Download pinned schemas and validate rendered labs
bash scripts/validate.sh            # Reuse downloaded schemas offline
```

Render before schema validation. Local checks cover manifest structure and demo wiring; use the walkthrough to verify controller behavior on your cluster.
