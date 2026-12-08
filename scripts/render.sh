#!/usr/bin/env bash
# Generate local manifests; never contacts or changes a cluster.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
usage() {
  echo 'Usage: bash scripts/render.sh [--config FILE] [--platform openshift|kubernetes] [--repo-url URL] [--revision REV] [--namespace NS] [--instance NAME] [--gpg-key-id ID] [--github-app-id ID] [--github-installation-id ID] [--output DIR]'
}
(($#)) || { usage; exit 0; }
platform=openshift repo_url=https://github.com/MooseStack/argocd-gitops-demo.git revision=main
namespace='' instance='' gpg_key_id=CHANGE_ME github_app_id=0 github_installation_id=0 output=rendered
# Load a plain YAML profile first; explicit flags always take precedence.
args=("$@")
config=''
while (($#)); do
  if [[ "$1" == --config ]]; then
    config=${2:?Missing value for --config}; shift 2
  else
    shift
  fi
done
for dependency in helm jq; do
  command -v "$dependency" >/dev/null || { echo "Missing required command: $dependency" >&2; exit 1; }
done
if [[ -n "$config" ]]; then
  profile=$(bash "$root/scripts/yaml.sh" json < "$config" | jq -ce '
    if length != 1 or (.[0] | type) != "object" then error("Config must be one YAML mapping") else .[0] end |
    if (keys - ["platform","repo_url","revision","namespace","instance","gpg_key_id","github_app_id","github_installation_id"] | length) > 0
    then error("Unknown config key") else . end |
    if all(.[]; type == "string" or type == "number") then . else error("Config values must be strings or numbers") end')
  while IFS= read -r variable; do
    printf -v "$variable" '%s' "$(jq -r --arg key "$variable" '.[$key]' <<< "$profile")"
  done < <(jq -r 'keys[]' <<< "$profile")
fi
set -- "${args[@]}"
while (($#)); do
  option=$1; shift
  case "$option" in
    --help|-h) usage; exit 0;;
    --config) shift; continue;;
    --output|--platform|--repo-url|--revision|--namespace|--instance|--gpg-key-id|--github-app-id|--github-installation-id)
      variable=${option#--}; variable=${variable//-/_};;
    *) echo "Unknown option: $option" >&2; exit 1;;
  esac
  (($#)) || { echo "Missing value for $option" >&2; exit 1; }
  printf -v "$variable" '%s' "$1"; shift
done
[[ "$platform" == openshift || "$platform" == kubernetes ]] || { echo 'Invalid platform' >&2; exit 1; }
# Keep an auto-discovered installation selected across later profile renders.
if [[ -z "$namespace" && -z "$instance" && -f "$output/.discovered-target.json" ]]; then
  if [[ $(jq -er .platform "$output/.discovered-target.json") == "$platform" ]]; then
    namespace=$(jq -er .namespace "$output/.discovered-target.json")
    instance=$(jq -er .instance "$output/.discovered-target.json")
  fi
fi
if [[ -z "$namespace" ]]; then
  if [[ "$platform" == openshift ]]; then namespace=openshift-gitops; else namespace=argocd; fi
fi
if [[ -z "$instance" ]]; then
  if [[ "$platform" == openshift ]]; then instance=openshift-gitops; else instance=argocd; fi
fi
for name in "$namespace" "$instance"; do
  [[ ${#name} -le 63 && "$name" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || { echo 'Use valid Kubernetes namespace and instance names' >&2; exit 1; }
done
if [[ "$gpg_key_id" == CHANGE_ME && -f "$output/.integrity-key-id" ]]; then
  gpg_key_id=$(cat "$output/.integrity-key-id")
fi
[[ "$gpg_key_id" == CHANGE_ME || "$gpg_key_id" =~ ^[0-9A-Fa-f]{16,40}$ ]] || { echo 'GPG key ID must contain 16–40 hexadecimal characters' >&2; exit 1; }
[[ "$github_app_id" =~ ^(0|[1-9][0-9]*)$ && "$github_installation_id" =~ ^(0|[1-9][0-9]*)$ ]] || { echo 'GitHub IDs must be non-negative integers' >&2; exit 1; }
[[ ! -L "$output" ]] || { echo 'Output directory must not be a symlink' >&2; exit 1; }
if [[ -f "$output/settings.json" ]] && [[ $(jq -er .platform "$output/settings.json") != "$platform" ]]; then
  echo 'Use separate output directories for different platforms to avoid stale installation files.' >&2
  exit 1
fi
mkdir -p "$output"
jq -n --arg platform "$platform" --arg repo_url "$repo_url" --arg revision "$revision" \
  --arg namespace "$namespace" --arg instance "$instance" --arg gpg_key_id "$gpg_key_id" \
  --argjson github_app_id "$github_app_id" --argjson github_installation_id "$github_installation_id" \
  '{platform:$platform,repo_url:$repo_url,revision:$revision,namespace:$namespace,instance:$instance,gpg_key_id:$gpg_key_id,github_app_id:$github_app_id,github_installation_id:$github_installation_id}' > "$output/settings.json"
# Lab files and rendered bundles share the same names.
for source in "$root"/labs/*.yaml "$root"/install/"$platform"/*.yaml "$root"/install/optional/terminal-rbac.yaml; do
  # The OLM Subscription is applied before rendering/installation, as documented.
  [[ "$source" != */subscription.yaml ]] || continue
  if [[ "$source" == "$root"/labs/* ]]; then
    target="$output/${source##*/}"
  else
    target="$output/install/${source##*/}"
  fi
  mkdir -p "$(dirname -- "$target")"
  bash "$root/scripts/yaml.sh" json < "$source" |
    jq --slurpfile settings "$output/settings.json" -f "$root/scripts/render.jq" |
    bash "$root/scripts/yaml.sh" yaml > "$target"
done
echo "Rendered prerequisite setup and 11 feature bundles for $platform into $output"
