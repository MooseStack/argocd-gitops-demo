# Argo CD / OpenShift GitOps demo

Try ApplicationSets, progressive syncs, notifications, image updates, and Git promotion on one cluster. Dev, stage, and prod use separate namespaces.

Supports **OpenShift GitOps 1.22** and **upstream Argo CD 3.5.0**.

## Quick start

Use a disposable cluster with admin access. Install Git, Bash 4+, Helm, jq, curl, and `oc` or `kubectl`, then log in to your cluster.

Fork and clone this repo. From the repository root:

```bash
cp demo.example.yaml demo.local.yaml
# Set repo_url to your fork; choose platform: openshift or kubernetes.
bash scripts/setup.sh --config demo.local.yaml
```

Setup renders your settings, installs Argo CD, and creates the demo namespaces and permissions. On OpenShift, it installs the GitOps Operator if needed and configures its **default instance**. It prints UI and login instructions.

Push application changes to your fork before demonstrating them: Argo CD reads Git.

Build and push `docker.io/moosestack/argocd-gitops-demo:latest` before deploying the labs. The [UBI nginx image guide](apps/README.md#build-and-publish-the-ubi-nginx-image) covers the Containerfile, registry access, and updating the latest tag for Image Updater.

## Run the demo

```bash
bash scripts/demo.sh all
# Or apply one lab:
bash scripts/demo.sh apply applicationsets
bash scripts/demo.sh status
bash scripts/demo.sh list
```

After setup, `all` applies core, ApplicationSets, tracking, notifications, Image Updater, Helm, and impersonation in order. It validates each bundle on the server before applying and stops on the first error. Use `--output DIR` for a custom render directory. Image Updater requires its controller and registry access; it uses Argo CD write-back without Git write credentials (see [installation](docs/install.md)).

`all` skips source integrity (requires a signing key and pushing signed commits), Hydrator, and Promoter (require Git write credentials). It deploys lab resources; follow the walkthrough for observations, manual syncs, and failure experiments.

Follow the [walkthrough](docs/walkthrough.md) for each lab. Hydration and promotion need [GitHub credentials](docs/install.md#optional-github-credentials-for-hydration-and-promotion); source integrity needs a signing key. The walkthrough also uses the Argo CD CLI.

## More

| Task | Guide |
| --- | --- |
| Manual setup or existing installations | [Installation](docs/install.md) |
| Change workloads or labs | [Apps](apps/README.md) · [Labs](labs/README.md) |
| Configure scripts and render options | [Scripts](scripts/README.md) |
| Check supported features | [Feature coverage](docs/features.md) |
| Remove the demo | [Cleanup](docs/cleanup.md) |

Check local changes with `bash tests/test-demo.sh` and `bash tests/test-setup.sh`.
