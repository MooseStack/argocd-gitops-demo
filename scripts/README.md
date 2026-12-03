# Scripts worth keeping

Run commands from the repository root. The [installation guide](../docs/install.md) gives the full sequence. Apply lab YAML directly with `oc apply -f` (or `kubectl apply -f` on Kubernetes).

| Script | Why it exists |
| --- | --- |
| [render.sh](render.sh) | Configures ten lab bundles and platform settings consistently, including repository, revision, namespace, service accounts, GitHub IDs, and signing key. Runs locally. |
| [demo.sh](demo.sh) | Lists labs, checks or applies a selected lab with server validation, and shows Application status. Chooses the cluster CLI from rendered settings. |
| [install.sh](install.sh) | Handles the different OpenShift and upstream installation sequences, including API checks, namespace binding updates, configuration patches, and controller restarts. |
| [configure-github.sh](configure-github.sh) | Creates three related Secrets using rendered settings and a local private-key file. Avoids repeating credential setup. |
| [validate.sh](validate.sh) | Checks generated custom resources against pinned schemas and catches duplicate resources and unknown fields locally. |

```bash
bash scripts/render.sh --repo-url "$REPO_URL" --revision "$REVISION"
# Follow the installation guide before applying a lab.
oc apply --dry-run=server -f rendered/applicationsets.yaml
oc apply -f rendered/applicationsets.yaml
```

Use `bash scripts/render.sh --help` for configuration flags. Each run starts with defaults; repeat all custom flags or save them in a YAML profile based on [demo.example.yaml](../demo.example.yaml). Pass `--config demo.local.yaml` on each render; explicit flags override the profile regardless of argument order. Unknown profile keys fail before output is written. Profiles contain settings only, never credentials.

```bash
bash scripts/render.sh --config demo.local.yaml
bash scripts/demo.sh check applicationsets
bash scripts/demo.sh apply applicationsets
bash scripts/demo.sh status
```

`--output DIR` selects a different folder for render, validate, and demo. Use that folder in apply commands, as the installer's second argument, and as the GitHub helper's first argument. Switching platforms in an existing output directory is rejected to avoid mixing installation files; use separate directories. `KUBECTL` overrides the cluster CLI executable for install, credentials, and demo commands.

## Internal helpers

These files support the scripts above; they are not extra demo steps:

- [yaml.sh](yaml.sh) reads/writes YAML using the existing Helm dependency. Used by rendering, installation, validation, and tests.
- [render.jq](render.jq) substitutes known values and adjusts platform-specific fields while preserving ApplicationSet Go templates.
- [namespace-install.sh](namespace-install.sh) updates upstream namespaces and ServiceAccount binding subjects together.
- [schema.jq](schema.jq) converts CRD schemas into strict schemas for validation.

The renderer writes `rendered/settings.json`, one `rendered/<lab>.yaml` per lab, and platform settings under `rendered/install/`. Installation and credential setup also read the settings file.

Local checks: `bash tests/test-demo.sh`. After rendering, run `bash scripts/validate.sh --download` once to cache schemas; later runs can omit `--download`.

[Back to the demo](../README.md)
