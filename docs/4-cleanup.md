---
title: Cleanup
---

# Cleanup

Preview what will be removed from your current cluster:

```bash
bash scripts/cleanup.sh
```

Run cleanup:

```bash
bash scripts/cleanup.sh --yes
```

Cleanup stops promotion and image updates, removes the demo Applications and projects, then deletes the six demo namespaces and their workloads, notifications, and RBAC. It removes demo repository/webhook Secrets and restores saved Argo CD settings. The default Argo CD instance, GitOps Operator, and shared CRDs stay installed.

## Options

| Option | Purpose |
| --- | --- |
| `--dry-run` | Preview only; also the default. |
| `--yes` | Execute the cleanup. |
| `--output DIR` | Read settings and backups from a different render directory. |
| `--local` | Also remove generated output, local demo credentials/tools, and `demo.local.yaml`. Requires output named `rendered` or `rendered-*` inside this checkout. |
| `--keep-config` | Preserve Argo CD settings and the webhook Secret; remove the demo workloads and other credentials. |

For cluster and local cleanup:

```bash
bash scripts/cleanup.sh --yes --local
```

Use the same cluster context and rendered settings as installation. The script checks namespace labels and the saved instance UID before deleting anything. It waits for finalizers and stops on errors; resolve controller failures and rerun rather than stripping finalizers.

The OpenShift installer saves the instance's original spec under `rendered/.cleanup/` before its first change. Cleanup restores that saved spec, including the original feature settings; later manual instance edits will also be reverted. Keep this backup until cleanup completes. If setup targets a different OpenShift instance UID, it replaces the old backup with that instance's settings before applying demo changes; cleanup then restores the new instance's baseline. Older installations without a backup can use `--keep-config` and restore their settings manually. Kubernetes cleanup preserves its Argo CD installation and restores ConfigMap keys changed by setup, provided they still match the demo values. Later edits to those keys and unrelated settings are preserved. Use `--keep-config` to leave all controller settings unchanged.

Close promotion PRs, remove demo Git branches, revoke temporary GitHub App access, and remove imported GPG keys separately when no longer needed. Remote Git resources and signing keys are never deleted by the script. Console plugin activation is reverted only when its addition was recorded in the cleanup state.

[← Previous: Feature walkthrough](3-walkthrough.md) · [Documentation home](index.md)
