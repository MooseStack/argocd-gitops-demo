#!/usr/bin/env bash
# Remove demo resources, preserving the shared Argo CD installation.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"
output=rendered execute=false local_files=false keep_config=false
usage() {
  echo 'Usage: bash scripts/cleanup.sh [--dry-run | --yes] [--output DIR] [--local] [--keep-config]'
  echo 'Defaults to preview. --yes deletes cluster resources; --local also deletes local credentials and generated files.'
}
while (($#)); do
  case "$1" in
    --yes) execute=true; shift;;
    --dry-run) execute=false; shift;;
    --output) output=${2:?Missing output directory}; shift 2;;
    --local) local_files=true; shift;;
    --keep-config) keep_config=true; shift;;
    --help|-h) usage; exit 0;;
    *) usage >&2; exit 1;;
  esac
done
platform=$(jq -er '.platform | select(. == "openshift" or . == "kubernetes")' "$output/settings.json")
ns=$(jq -er '.namespace' "$output/settings.json")
instance=$(jq -er '.instance' "$output/settings.json")
cli=${KUBECTL:-}
if [[ -z "$cli" ]]; then
  if [[ "$platform" == openshift ]]; then cli=oc; else cli=kubectl; fi
fi
command -v "$cli" >/dev/null
echo "Cluster context: $("$cli" config current-context)"
echo "Argo CD: $ns/$instance (preserved)"
if ! $execute; then echo 'PREVIEW: no resources or files will be changed. Use --yes to execute.'; fi
run() {
  printf '%q ' "$@"; printf '\n'
  if $execute; then "$@"; fi
}
selector=demo.gitops/part-of=argocd-gitops-demo
namespaces=(demo-team demo-dev demo-stage demo-prod demo-isolation demo-verified)
for namespace in "${namespaces[@]}"; do
  object=$("$cli" get namespace "$namespace" --ignore-not-found -o json)
  if [[ -n "$object" ]] && ! jq -e '.metadata.labels["demo.gitops/part-of"] == "argocd-gitops-demo"' <<< "$object" >/dev/null; then
    echo "Refusing to delete namespace $namespace without the demo label." >&2
    exit 1
  fi
done
baseline="$output/.cleanup/argocd-before.json"
current=''
if [[ "$platform" == openshift ]] && ! $keep_config; then
  [[ -f "$baseline" ]] || { echo 'Missing saved Argo CD settings. Use --keep-config to remove workloads only; see docs/cleanup.md.' >&2; exit 1; }
  current=$("$cli" get argocd "$instance" -n "$ns" --ignore-not-found -o json)
  if [[ -n "$current" ]]; then
    jq -e --arg ns "$ns" --arg instance "$instance" --argjson current "$current" '
      .metadata.namespace == $ns and .metadata.name == $instance and .metadata.uid == $current.metadata.uid and (.spec | type == "object")' "$baseline" >/dev/null || {
      echo 'Saved settings do not match this Argo CD instance. Stopping before deletion.' >&2; exit 1;
    }
  fi
fi
if $local_files; then
  # Only remove generated directories inside this checkout, never arbitrary output paths.
  output_path=$(realpath -m -- "$output")
  [[ "$output_path" == "$root/rendered" || "$output_path" == "$root"/rendered-* && "${output_path#"$root/"}" != */* ]] || {
    echo '--local requires an output directory named rendered or rendered-* directly inside this repository.' >&2; exit 1;
  }
  [[ ! -L .demo-secrets && ! -L "$output" ]] || { echo 'Refusing local cleanup through symlinks.' >&2; exit 1; }
fi
apis=$("$cli" api-resources -o name)
has_api() { [[ $'\n'"$apis"$'\n' == *$'\n'"$1"$'\n'* ]]; }
delete_labeled() {
  local resource=$1 namespace=$2
  if has_api "$resource"; then
    run "$cli" delete "$resource" -n "$namespace" -l "$selector" --ignore-not-found --timeout=180s
  fi
}
# Stop promotion and image writes while their controllers are still available.
for resource in argocdcommitstatuses.promoter.argoproj.io promotionstrategies.promoter.argoproj.io changetransferpolicies.promoter.argoproj.io pullrequests.promoter.argoproj.io commitstatuses.promoter.argoproj.io gitrepositories.promoter.argoproj.io scmproviders.promoter.argoproj.io imageupdaters.argocd-image-updater.argoproj.io; do
  delete_labeled "$resource" "$ns"
done
delete_labeled applicationsets.argoproj.io demo-team
for namespace in demo-team "$ns"; do
  delete_labeled applications.argoproj.io "$namespace"
done
delete_labeled appprojects.argoproj.io "$ns"
# Detach the webhook before deleting its Secret; restore the original instance spec.
if [[ -n "$current" ]]; then
  patch=$(jq -c --argjson current "$current" '[
    {op:"test",path:"/metadata/uid",value:.metadata.uid},
    {op:"test",path:"/metadata/resourceVersion",value:$current.metadata.resourceVersion},
    {op:"replace",path:"/spec",value:.spec}]' "$baseline")
  # ResourceVersion changes during workload cleanup; re-read it immediately before patching.
  if $execute; then
    current=$("$cli" get argocd "$instance" -n "$ns" -o json)
    patch=$(jq -c --argjson current "$current" '.[1].value = $current.metadata.resourceVersion' <<< "$patch")
  fi
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  printf '%s\n' "$patch" > "$work/restore-argocd.json"
  run "$cli" patch argocd "$instance" -n "$ns" --type=json --patch-file "$work/restore-argocd.json"
fi
if [[ "$platform" == openshift ]] && $keep_config; then
  echo 'Instance settings and webhook Secret retained (--keep-config).'
else
  run "$cli" delete secret demo-github-webhook -n "$ns" --ignore-not-found
fi
run "$cli" delete secret demo-repository demo-repository-write demo-promoter-github -n "$ns" --ignore-not-found
# The namespaces contain the workloads, tenant notification settings, and scoped RBAC.
run "$cli" delete namespace "${namespaces[@]}" --ignore-not-found --timeout=180s
if [[ -f "$output/.cleanup/console-plugin-added" ]]; then
  plugins=$("$cli" get console.operator.openshift.io cluster -o json)
  index=$(jq -r '(.spec.plugins // []) | index("gitops-plugin") // empty' <<< "$plugins")
  if [[ -n "$index" ]]; then
    run "$cli" patch console.operator.openshift.io cluster --type=json -p "[{\"op\":\"test\",\"path\":\"/spec/plugins/$index\",\"value\":\"gitops-plugin\"},{\"op\":\"remove\",\"path\":\"/spec/plugins/$index\"}]"
  fi
fi
if $local_files; then
  run rm -rf -- "$output_path" "$root/.demo-secrets"
  run rm -f -- "$root/demo.local.yaml"
fi
echo 'Cleanup plan finished. Shared Argo CD, Operators, CRDs, and remote Git branches are preserved.'
