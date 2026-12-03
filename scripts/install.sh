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
  "$cli" apply -f "$output/install/argocd.yaml"
  echo "The Operator is reconciling the demo instance. Check its pods before continuing."
else
  echo "Usage: $0 kubernetes|openshift [rendered-directory]" >&2
  exit 1
fi
"$cli" apply -f "$output/core.yaml"
echo "Core installed. Follow docs/walkthrough.md to run each feature lab."
