#!/usr/bin/env bash
# Shortcuts for presenting already-rendered labs. No implicit installation.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
usage() {
  echo 'Usage: bash scripts/demo.sh list|check LAB|apply LAB|all|status [--output DIR]'
  echo 'all applies core and labs without Git writes; run setup.sh first.'
  echo 'Excludes integrity, hydrator, and promoter. Requires the Image Updater controller.'
}
action=${1:-help}
(($# == 0)) || shift
lab=''
if [[ "$action" == check || "$action" == apply ]]; then
  lab=${1:?Choose a lab; use scripts/demo.sh list}
  shift
  [[ "$lab" != */* && -f "$root/labs/$lab.yaml" ]] || { echo "Unknown lab: $lab" >&2; exit 1; }
fi
output=rendered
while (($#)); do
  case "$1" in
    --output) output=${2:?Missing output directory}; shift 2;;
    *) usage >&2; exit 1;;
  esac
done
case "$action" in
  help|--help|-h) usage; exit 0;;
  list)
    for file in "$root"/labs/*.yaml; do name=${file##*/}; echo "${name%.yaml}"; done
    exit 0;;
  check|apply|all|status) ;;
  *) usage >&2; exit 1;;
esac
platform=$(jq -er '.platform | select(. == "openshift" or . == "kubernetes")' "$output/settings.json")
ns=$(jq -er '.namespace | strings | select(length > 0)' "$output/settings.json")
cli=${KUBECTL:-}
if [[ -z "$cli" ]]; then
  if [[ "$platform" == openshift ]]; then cli=oc; else cli=kubectl; fi
fi
command -v "$cli" >/dev/null || { echo "Missing required command: $cli" >&2; exit 1; }
"$cli" config current-context
if [[ "$action" == status ]]; then
  "$cli" get applications,applicationsets -n demo-team -l demo.gitops/part-of=argocd-gitops-demo
  "$cli" get applications,appprojects -n "$ns" -l demo.gitops/part-of=argocd-gitops-demo
else
  labs=("$lab")
  if [[ "$action" == all ]]; then
    labs=(core applicationsets tracking notifications image-updater helm impersonation)
    echo 'Applying labs without Git writes. Skipping integrity, hydrator, and promoter.'
  fi
  # Check every input before changing the cluster.
  for lab in "${labs[@]}"; do
    [[ -f "$output/$lab.yaml" ]] || { echo "Render $lab first." >&2; exit 1; }
  done
  for lab in "${labs[@]}"; do
    echo "Checking $lab"
    "$cli" apply --dry-run=server -f "$output/$lab.yaml"
    if [[ "$action" == apply || "$action" == all ]]; then
      echo "Applying $lab"
      "$cli" apply -f "$output/$lab.yaml"
    fi
  done
fi
