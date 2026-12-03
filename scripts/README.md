# Scripts worth keeping

Run commands from the repository root. The [installation guide](../docs/install.md) gives the full sequence. Apply lab YAML directly with `oc apply -f` (or `kubectl apply -f` on Kubernetes).

| Script | Why it exists |
| --- | --- |
| [cleanup.sh](cleanup.sh) | Previews or deletes demo resources and restores saved OpenShift instance settings. Use `--yes` to execute. |
| [setup.sh](setup.sh) | Checks tools, renders settings, installs GitOps on OpenShift if needed, and runs the base installer. Prints UI/login commands. |
| [render.sh](render.sh) | Configures ten lab bundles and platform settings consistently, including repository, revision, namespace, service accounts, GitHub IDs, and signing key. Runs locally. |
| [demo.sh](demo.sh) | Lists labs, checks or applies a selected lab, applies labs without Git writes with `all`, and shows Application status. Chooses the cluster CLI from rendered settings. |
| [install.sh](install.sh) | Handles the different OpenShift and upstream installation sequences, including API checks, default-instance configuration, scoped sync identities, readiness checks, configuration patches, and controller restarts. |
| [configure-github.sh](configure-github.sh) | Creates three related Secrets using rendered settings and a local private-key file. Avoids repeating credential setup. |
| [validate.sh](validate.sh) | Checks generated custom resources against pinned schemas and catches duplicate resources and unknown fields locally. |

Start with `bash scripts/setup.sh --config demo.local.yaml`. It accepts the renderer's options, including `--platform kubernetes` and `--output DIR`. With no options, it uses `demo.local.yaml` when present. OpenShift setup reuses the default instance and any existing GitOps Subscription; a new installation selects channel `gitops-1.22`. Kubernetes setup installs the pinned upstream bundle. Use the manual installation guide for an existing Kubernetes installation or a custom OpenShift operator configuration.

For rendering without cluster changes:

```bash
bash scripts/render.sh --repo-url "$REPO_URL" --revision "$REVISION"
# Follow the installation guide before applying a lab.
oc apply --dry-run=server -f rendered/applicationsets.yaml
oc apply -f rendered/applicationsets.yaml
```

Use `bash scripts/render.sh --help` for configuration flags. Each run starts with defaults; repeat all custom flags or save them in a YAML profile based on [demo.example.yaml](../demo.example.yaml). Pass `--config demo.local.yaml` on each render; explicit flags override the profile regardless of argument order. Unknown profile keys fail before output is written. Profiles contain settings only, never credentials.

```bash
bash scripts/render.sh --config demo.local.yaml
bash scripts/demo.sh all
bash scripts/demo.sh check applicationsets
bash scripts/demo.sh apply applicationsets
bash scripts/demo.sh status
```

After setup, `all` applies core, applicationsets, tracking, notifications, image-updater, helm, and impersonation in that order, with a server dry-run before each apply. It stops on the first error. Image Updater requires its controller and registry access and uses Argo CD write-back. Integrity is excluded because its walkthrough requires pushing signed commits; Hydrator and Promoter require Git write credentials. The command deploys resources; manual syncs and walkthrough experiments remain presenter steps.

`--output DIR` selects a different folder for render, validate, and demo. Use that folder in apply commands, as the installer's second argument, and as the GitHub helper's first argument. Switching platforms in an existing output directory is rejected to avoid mixing installation files; use separate directories. `KUBECTL` overrides the cluster CLI executable for install, credentials, and demo commands.

## Internal helpers

These files support the scripts above; they are not extra demo steps:

- [yaml.sh](yaml.sh) reads/writes YAML using the existing Helm dependency. Used by rendering, installation, validation, and tests.
- [render.jq](render.jq) substitutes known values and adjusts platform-specific fields while preserving ApplicationSet Go templates.
- [namespace-install.sh](namespace-install.sh) updates upstream namespaces and ServiceAccount binding subjects together.
- [schema.jq](schema.jq) converts CRD schemas into strict schemas for validation.

The renderer writes `rendered/settings.json`, one `rendered/<lab>.yaml` per lab, and platform settings and optional terminal RBAC under `rendered/install/`. On OpenShift, notification ConfigMaps are converted to the Operator-owned NotificationsConfiguration API. Installation and credential setup also read the settings file.

Local checks: `bash tests/test-demo.sh`. After rendering, run `bash scripts/validate.sh --download` once to cache schemas; later runs can omit `--download`.

[Back to the demo](../README.md)
