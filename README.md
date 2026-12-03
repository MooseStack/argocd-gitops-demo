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

## Run the demo

```bash
bash scripts/demo.sh apply applicationsets
bash scripts/demo.sh status
bash scripts/demo.sh list
```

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
