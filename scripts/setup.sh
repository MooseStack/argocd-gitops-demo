#!/usr/bin/env bash
# Render settings and install the base demo on the selected cluster.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"
if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
  echo 'Usage: bash scripts/setup.sh [--config FILE] [render.sh options]'
  echo 'With no options, uses demo.local.yaml if present; otherwise defaults to OpenShift.'
  echo 'Checks tools, renders settings, installs Argo CD, and applies the core lab.'
  exit 0
fi
for dependency in git helm jq curl; do
  command -v "$dependency" >/dev/null || { echo "Missing required command: $dependency" >&2; exit 1; }
done
args=("$@")
if ((${#args[@]} == 0)); then
  if [[ -f demo.local.yaml ]]; then args=(--config demo.local.yaml); else args=(--platform openshift); fi
fi
output=rendered
for ((index=0; index<${#args[@]}; index++)); do
  if [[ "${args[$index]}" == --output ]]; then output=${args[$((index+1))]:?Missing output directory}; fi
done
bash scripts/render.sh "${args[@]}"
platform=$(jq -er .platform "$output/settings.json")
ns=$(jq -er .namespace "$output/settings.json")
instance=$(jq -er .instance "$output/settings.json")
cli=${KUBECTL:-}
if [[ -z "$cli" ]]; then
  if [[ "$platform" == openshift ]]; then cli=oc; else cli=kubectl; fi
fi
command -v "$cli" >/dev/null || { echo "Missing required command: $cli" >&2; exit 1; }
"$cli" config current-context
"$cli" auth can-i get namespaces --quiet
if [[ "$platform" == openshift ]]; then
  # Reuse an existing subscription, including installations in another namespace.
  subscriptions=$("$cli" get subscriptions.operators.coreos.com -A -o json)
  count=$(jq '[.items[] | select(.spec.name == "openshift-gitops-operator")] | length' <<< "$subscriptions")
  if ((count > 1)); then
    echo 'Multiple GitOps subscriptions found; resolve them before setup. See docs/install.md.' >&2
    exit 1
  elif ((count == 0)); then
    channels=$("$cli" get packagemanifest openshift-gitops-operator -n openshift-marketplace -o jsonpath='{.status.channels[*].name}')
    [[ " $channels " == *' gitops-1.22 '* ]] || { echo 'Catalog does not offer gitops-1.22. See docs/install.md.' >&2; exit 1; }
    "$cli" apply --dry-run=server -f install/openshift/subscription.yaml
    "$cli" apply -f install/openshift/subscription.yaml
    subscription=openshift-gitops-operator
    operator_ns=openshift-operators
  else
    subscription=$(jq -r '.items[] | select(.spec.name == "openshift-gitops-operator") | .metadata.name' <<< "$subscriptions")
    operator_ns=$(jq -r '.items[] | select(.spec.name == "openshift-gitops-operator") | .metadata.namespace' <<< "$subscriptions")
  fi
  "$cli" wait "subscription/$subscription" -n "$operator_ns" --for=jsonpath='{.status.installedCSV}' --timeout=300s
  csv=$("$cli" get subscription "$subscription" -n "$operator_ns" -o jsonpath='{.status.installedCSV}')
  "$cli" wait "csv/$csv" -n "$operator_ns" --for=jsonpath='{.status.phase}'=Succeeded --timeout=300s
  if [[ "$ns" == openshift-gitops && "$instance" == openshift-gitops ]]; then
    "$cli" wait --for=create "argocd/$instance" -n "$ns" --timeout=300s
  fi
fi
bash scripts/install.sh "$platform" "$output"
if [[ "$platform" == openshift ]]; then
  host=$("$cli" get route "$instance-server" -n "$ns" -o jsonpath='{.spec.host}')
  echo "Argo CD: https://$host"
  echo "Login: admin, or your configured OpenShift login."
  echo "Admin password: $cli extract secret/$instance-cluster -n $ns --keys=admin.password --to=-"
else
  echo "Open the UI: $cli port-forward -n $ns svc/argocd-server 8080:443"
  echo "Admin password: argocd admin initial-password -n $ns"
fi
echo "Next: bash scripts/demo.sh apply applicationsets --output $output"
