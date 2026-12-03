#!/usr/bin/env bash
set -euo pipefail
platform="${1:-openshift}"
output="${2:-rendered}"
[[ "$platform" == openshift || "$platform" == kubernetes ]] || {
  echo "Usage: $0 kubernetes|openshift [rendered-directory]" >&2
  exit 1
}
cli="${KUBECTL:-}"
if [[ -z "$cli" ]]; then
  if [[ "$platform" == openshift ]]; then cli=oc; else cli=kubectl; fi
fi
command -v "$cli" >/dev/null
ns="$(jq -er .namespace "$output/settings.json")"
configured="$(jq -er .platform "$output/settings.json")"
if [[ "$platform" != "$configured" ]]; then
  echo "Rendered platform is $configured; re-render for $platform first." >&2
  exit 1
fi
"$cli" config current-context
"$cli" create namespace "$ns" --dry-run=client -o yaml | "$cli" apply -f -
if [[ "$platform" == kubernetes ]]; then
  version="${ARGOCD_VERSION:-v3.5.0}"
  curl -fsSL "https://raw.githubusercontent.com/argoproj/argo-cd/$version/manifests/install-with-hydrator.yaml" |
    bash scripts/namespace-install.sh "$ns" |
    "$cli" apply --server-side -n "$ns" -f -
  "$cli" wait --for=condition=Established crd/applications.argoproj.io crd/appprojects.argoproj.io crd/applicationsets.argoproj.io --timeout=180s
  "$cli" patch cm argocd-cm -n "$ns" --type merge --patch-file "$output/install/argocd-cm.yaml"
  "$cli" patch cm argocd-cmd-params-cm -n "$ns" --type merge --patch-file "$output/install/argocd-cmd-params-cm.yaml"
  "$cli" rollout restart -n "$ns" deployment/argocd-server deployment/argocd-applicationset-controller deployment/argocd-notifications-controller statefulset/argocd-application-controller
  "$cli" rollout status -n "$ns" deployment/argocd-server --timeout=300s
  "$cli" rollout status -n "$ns" statefulset/argocd-application-controller --timeout=300s
elif [[ "$platform" == openshift ]]; then
  # OpenShift GitOps 1.22 must be installed by OLM first. Fail before CR fields can be pruned.
  for field in sourceHydrator imageUpdater applicationSet.sourceNamespaces notifications.sourceNamespaces; do
    "$cli" explain "argocd.spec.$field" --api-version=argoproj.io/v1beta1 >/dev/null
  done
  instance="$(jq -er .instance "$output/settings.json")"
  if ! "$cli" get argocd -n "$ns" -o json | jq -e --arg instance "$instance" 'all(.items[]; .metadata.name == $instance)' >/dev/null; then
    echo "Use a dedicated namespace: another Argo CD instance exists in $ns (shared ConfigMaps would conflict)." >&2
    exit 1
  fi
  if "$cli" get argocd "$instance" -n "$ns" >/dev/null 2>&1; then
    mkdir -p "$output/.cleanup"
    if [[ ! -f "$output/.cleanup/argocd-before.json" ]]; then
      "$cli" get argocd "$instance" -n "$ns" -o json |
        jq -e '{apiVersion,kind,metadata:{name:.metadata.name,namespace:.metadata.namespace,uid:.metadata.uid},spec} | select(.spec != null and .metadata.uid != null)' > "$output/.cleanup/argocd-before.json.tmp"
      mv "$output/.cleanup/argocd-before.json.tmp" "$output/.cleanup/argocd-before.json"
    fi
    # Patch only demo settings; preserve default-instance OAuth, RBAC and resource limits.
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    bash scripts/yaml.sh json < "$output/install/argocd.yaml" | jq '.[0] | {spec:.spec}' > "$work/argocd-patch.json"
    "$cli" patch argocd "$instance" -n "$ns" --type merge --patch-file "$work/argocd-patch.json"
  elif [[ "$instance" == openshift-gitops && "$ns" == openshift-gitops ]]; then
    echo "Wait for the GitOps Operator to create its default openshift-gitops instance, then rerun installation." >&2
    exit 1
  else
    "$cli" apply -f "$output/install/argocd.yaml"
  fi
  echo "The Operator is reconciling the selected instance."
else
  echo "Usage: $0 kubernetes|openshift [rendered-directory]" >&2
  exit 1
fi
"$cli" apply -f "$output/core.yaml"
if [[ "$platform" == openshift ]]; then
  "$cli" wait -n "$ns" "argocd/$instance" --for=jsonpath='{.status.phase}'=Available --timeout=300s
fi
echo "Core installed. Follow docs/walkthrough.md to run each feature lab."
