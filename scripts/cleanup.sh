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
# Include the former Rollouts namespace for cleanup of older installations.
namespaces=(demo-team demo-dev demo-stage demo-prod demo-isolation demo-verified demo-tracking demo-notifications demo-image-updater demo-helm demo-hydrated-dev demo-hydrated-stage demo-hydrated-prod demo-rollout-canary demo-rollout-bluegreen demo-rollouts demo-console)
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
  [[ -f "$baseline" ]] || { echo 'Missing saved Argo CD settings. Use --keep-config to remove workloads only; see docs/4-cleanup.md.' >&2; exit 1; }
  current=$("$cli" get argocd "$instance" -n "$ns" --ignore-not-found -o json)
  if [[ -n "$current" ]]; then
    jq -e --arg ns "$ns" --arg instance "$instance" --argjson current "$current" '
      .metadata.namespace == $ns and .metadata.name == $instance and .metadata.uid == $current.metadata.uid and (.spec | type == "object")' "$baseline" >/dev/null || {
      echo 'Saved settings do not match this Argo CD instance. Stopping before deletion.' >&2; exit 1;
    }
  fi
fi
# Validate saved ConfigMaps before deleting workloads on reused upstream instances.
if [[ "$platform" == kubernetes ]] && ! $keep_config; then
  for name in argocd-cm argocd-cmd-params-cm; do
    baseline_cm="$output/.cleanup/$name-before.json"
    [[ -f "$baseline_cm" ]] || continue
    object=$("$cli" get cm "$name" -n "$ns" -o json)
    jq -e --arg ns "$ns" --arg name "$name" --argjson current "$object" '
      .metadata.namespace == $ns and .metadata.name == $name and .metadata.uid == $current.metadata.uid' "$baseline_cm" >/dev/null || {
      echo "Saved settings do not match ConfigMap $name. Stopping before deletion." >&2; exit 1;
    }
  done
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
for namespace in demo-team demo-notifications "$ns"; do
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
if [[ "$platform" == kubernetes ]] && ! $keep_config; then
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  restored=false
  for name in argocd-cm argocd-cmd-params-cm; do
    baseline_cm="$output/.cleanup/$name-before.json"
    applied_cm="$output/.cleanup/$name-applied.json"
    [[ -f "$baseline_cm" && -f "$applied_cm" ]] || continue
    "$cli" get cm "$name" -n "$ns" -o json > "$work/current.json"
    # Only undo demo values that have not been edited again since setup.
    jq -n --slurpfile before "$baseline_cm" --slurpfile applied "$applied_cm" --slurpfile current "$work/current.json" '
      $before[0] as $before | $applied[0].data as $applied | $current[0] as $current |
      [{op:"test",path:"/metadata/uid",value:$before.metadata.uid},
       {op:"test",path:"/metadata/resourceVersion",value:$current.metadata.resourceVersion}] +
      [($applied | keys[]) as $key |
        select($current.data[$key] == $applied[$key]) |
        ($key | gsub("~";"~0") | gsub("/";"~1")) as $escaped |
        if $before.data | has($key) then
          {op:"add",path:("/data/" + $escaped),value:$before.data[$key]}
        else {op:"remove",path:("/data/" + $escaped)} end]' > "$work/restore-cm.json"
    if jq -e 'length > 2' "$work/restore-cm.json" >/dev/null; then
      run "$cli" patch cm "$name" -n "$ns" --type=json --patch-file "$work/restore-cm.json"
      restored=true
    fi
  done
  if $restored; then
    controller=$("$cli" get statefulset argocd-application-controller -n "$ns" --ignore-not-found -o name)
    if [[ -z "$controller" ]]; then controller=deployment/argocd-application-controller; fi
    run "$cli" rollout restart -n "$ns" deployment/argocd-server deployment/argocd-applicationset-controller deployment/argocd-notifications-controller "$controller"
  fi
fi
if $keep_config; then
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
