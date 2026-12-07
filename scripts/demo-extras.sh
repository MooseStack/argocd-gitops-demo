#!/usr/bin/env bash
# Sourced by demo.sh after settings and CLI selection; optional labs stay opt-in.
if [[ "$lab" == console || "$lab" == webhook-secrets ]] && [[ "$platform" != openshift ]]; then
  echo "$lab requires OpenShift GitOps." >&2
  exit 1
fi
instance=$(jq -er .instance "$output/settings.json")
explain "$lab"
if [[ "$action" == observe ]]; then
  echo 'Snapshot only: rerun while reconciliation progresses. Missing resources may still be starting.'
  case "$lab" in
    console)
      "$cli" get consoleplugins
      "$cli" get console.operator.openshift.io cluster -o 'jsonpath={.spec.plugins}{"\n"}';;
    terminal)
      if [[ "$platform" == openshift ]]; then
        "$cli" get argocd "$instance" -n "$ns" -o 'jsonpath={.spec.webTerminalEnabled}{"\n"}'
      else
        "$cli" get cm argocd-cm -n "$ns" -o 'jsonpath={.data.exec\.enabled}{"\n"}'
      fi
      "$cli" get role,rolebinding demo-terminal -n demo-tracking
      "$cli" get pods -n demo-tracking;;
    webhook-secrets)
      "$cli" get argocd "$instance" -n "$ns" -o 'jsonpath={.spec.webhookSecrets.github.webhookSecretRef}{"\n"}'
      "$cli" get secret demo-github-webhook -n "$ns" -o json |
        jq -r '"Standalone token key present: \((.data // {}) | has("token"))"'
      # Setup requires a single Argo CD instance per namespace.
      "$cli" get secrets -n "$ns" -o json |
        jq -r '[.items[] | select((.data // {}) | has("webhook.github.secret"))] as $shared |
          "GitHub webhook key present in shared Secret: \($shared | length > 0)",
          ($shared[] | "Shared Secret: \(.metadata.name)")';;
  esac
  exit 0
fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# Validate all parts before the first write, as in the manifest-based labs.
patch_args=()
case "$lab" in
  console)
    "$cli" get consoleplugin gitops-plugin >/dev/null
    "$cli" get console.operator.openshift.io cluster -o json > "$work/console.json"
    if jq -e '(.spec.plugins // []) | index("gitops-plugin") != null' "$work/console.json" >/dev/null; then
      echo 'GitOps console plugin already enabled. Refresh the console.'
      exit 0
    fi
    jq '{metadata:{resourceVersion:.metadata.resourceVersion},spec:{plugins:((.spec.plugins // []) + ["gitops-plugin"])}}' \
      "$work/console.json" > "$work/patch.json"
    patch_args=(console.operator.openshift.io cluster);;
  terminal)
    [[ -f "$output/install/terminal-rbac.yaml" ]] || { echo 'Render terminal RBAC first.' >&2; exit 1; }
    if [[ "$platform" == openshift ]]; then
      [[ -f "$output/install/web-terminal.yaml" ]] || { echo 'Render the terminal patch first.' >&2; exit 1; }
      "$cli" explain argocd.spec.webTerminalEnabled --api-version=argoproj.io/v1beta1 >/dev/null
      cp "$output/install/web-terminal.yaml" "$work/patch.json"
      patch_args=(argocd "$instance" -n "$ns")
    else
      printf '%s\n' '{"data":{"exec.enabled":"true"}}' > "$work/patch.json"
      patch_args=(configmap argocd-cm -n "$ns")
    fi;;
  webhook-secrets)
    token=.demo-secrets/webhook-token
    [[ -s "$token" && -r "$token" ]] || { echo "Save a webhook token in $token with owner-only permissions first." >&2; exit 1; }
    "$cli" explain argocd.spec.webhookSecrets --api-version=argoproj.io/v1beta1 >/dev/null
    # Keep credentials out of argv, logs, rendered output, and apply annotations.
    chmod 700 "$work"
    "$cli" create secret generic demo-github-webhook -n "$ns" \
      --from-file="token=$token" --dry-run=client -o json > "$work/secret.json"
    chmod 600 "$work/secret.json"
    printf '%s\n' '{"spec":{"webhookSecrets":{"github":{"webhookSecretRef":{"name":"demo-github-webhook","key":"token"}}}}}' > "$work/patch.json"
    patch_args=(argocd "$instance" -n "$ns");;
esac
if ((${#patch_args[@]})); then
  "$cli" patch "${patch_args[@]}" --type merge --patch-file "$work/patch.json" --dry-run=server -o name
fi
case "$lab" in
  terminal) "$cli" apply --dry-run=server -f "$output/install/terminal-rbac.yaml";;
  webhook-secrets) "$cli" apply --server-side --field-manager=demo-webhook --dry-run=server -f "$work/secret.json" -o name;;
esac
[[ "$action" != check ]] || exit 0
case "$lab" in
  terminal) "$cli" apply -f "$output/install/terminal-rbac.yaml";;
  webhook-secrets) "$cli" apply --server-side --field-manager=demo-webhook -f "$work/secret.json" -o name;;
esac
if ((${#patch_args[@]})); then
  "$cli" patch "${patch_args[@]}" --type merge --patch-file "$work/patch.json" -o name
fi
if [[ "$lab" == console ]]; then
  mkdir -p "$output/.cleanup"
  touch "$output/.cleanup/console-plugin-added"
fi
echo "Resources configured; inspect with: bash scripts/demo.sh observe $lab --output $output"
