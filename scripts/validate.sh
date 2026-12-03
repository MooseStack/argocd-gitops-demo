#!/usr/bin/env bash
# Helm's JSON Schema validator checks pinned CRD schemas offline.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
output=rendered schema_dir='' download=false
while (($#)); do
  case "$1" in
    --output) output=${2:?}; shift 2;;
    --schema-dir) schema_dir=${2:?}; shift 2;;
    --download) download=true; shift;;
    --help|-h) echo 'Usage: validate.sh [--output DIR] [--schema-dir DIR] [--download]'; exit;;
    *) echo "Unknown option: $1" >&2; exit 1;;
  esac
done
schema_dir=${schema_dir:-$output/.schemas}
mkdir -p "$schema_dir"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/chart"
printf 'apiVersion: v2\nname: schema-check\nversion: 0.1.0\n' > "$work/chart/Chart.yaml"
argo=https://raw.githubusercontent.com/argoproj/argo-cd/v3.5.0/manifests/crds
promoter=https://raw.githubusercontent.com/argoproj-labs/gitops-promoter/v0.35.0/config/crd/bases
kinds=(Application ApplicationSet AppProject ImageUpdater PromotionStrategy ScmProvider GitRepository ArgoCDCommitStatus)
files=(application applicationset appproject imageupdater promotionstrategies scmproviders gitrepositories argocdcommitstatuses)
for index in "${!kinds[@]}"; do
  kind=${kinds[$index]} file=${files[$index]}-crd.yaml
  case "$kind" in
    Application|ApplicationSet|AppProject) url=$argo/$file;;
    ImageUpdater) url=https://raw.githubusercontent.com/argoproj-labs/argocd-image-updater/v1.1.0/config/crd/bases/argocd-image-updater.argoproj.io_imageupdaters.yaml;;
    *) url=$promoter/promoter.argoproj.io_${files[$index]}.yaml;;
  esac
  if $download; then curl -fsSL "$url" -o "$schema_dir/$file"; fi
  [[ -f "$schema_dir/$file" ]] || { echo "Missing $schema_dir/$file; run with --download once" >&2; exit 1; }
  bash "$root/scripts/yaml.sh" json < "$schema_dir/$file" |
    jq --arg kind "$kind" -f "$root/scripts/schema.jq" > "$work/$kind.json"
done
jq -s '{type:"object",properties:{resources:{type:"array",items:{oneOf:.}}},required:["resources"]}' "$work"/*.json > "$work/chart/values.schema.json"
count=0
for path in "$output"/*.yaml; do
  [[ -f "$path" ]] || continue
  bash "$root/scripts/yaml.sh" json < "$path" > "$work/objects.json"
  jq -e 'group_by([.kind,.metadata.namespace,.metadata.name]) | all(.[]; length == 1)' "$work/objects.json" >/dev/null || { echo "Duplicate resources in $path" >&2; exit 1; }
  jq --argjson kinds '["Application","ApplicationSet","AppProject","ImageUpdater","PromotionStrategy","ScmProvider","GitRepository","ArgoCDCommitStatus"]' \
    '{resources:map(select(.kind as $k | $kinds | index($k)))}' "$work/objects.json" > "$work/values.json"
  number=$(jq '.resources | length' "$work/values.json")
  count=$((count + number))
  helm template schema-check "$work/chart" -f "$work/values.json" >/dev/null
done
((count > 0)) || { echo 'No custom resources found; render the demo first' >&2; exit 1; }
echo "Validated $count custom resources against pinned upstream schemas. Kubernetes CEL and admission checks require server dry-run."
