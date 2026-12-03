#!/usr/bin/env bash
# Read the GitHub App private key from disk; never put key contents in argv or generated YAML.
set -euo pipefail
output="${1:-rendered}"
key="${2:-.demo-secrets/github-app.pem}"
cli="${KUBECTL:-}"
settings=$(jq -er '.namespace, .repo_url, .github_app_id, .github_installation_id, .platform' "$output/settings.json")
readarray -t config <<< "$settings"
ns="${config[0]}"; repo="${config[1]}"; app_id="${config[2]}"; installation_id="${config[3]}"
if [[ -z "$cli" ]]; then
  if [[ "${config[4]}" == openshift ]]; then cli=oc; else cli=kubectl; fi
fi
[[ -r "$key" ]] || { echo "Missing GitHub App private-key file: $key" >&2; exit 1; }
[[ "$app_id" != 0 && "$installation_id" != 0 ]] || { echo "Render with GitHub App and installation IDs first." >&2; exit 1; }
for mode in repository repository-write; do
  "$cli" create secret generic "demo-$mode" -n "$ns" \
    --from-literal="url=$repo" --from-literal=type=git \
    --from-literal="githubAppID=$app_id" --from-literal="githubAppInstallationID=$installation_id" \
    --from-file="githubAppPrivateKey=$key" --dry-run=client -o json |
    jq --arg mode "$mode" '.metadata.labels = {"argocd.argoproj.io/secret-type":$mode,"demo.gitops/part-of":"argocd-gitops-demo"}' |
    "$cli" apply -f -
done
"$cli" create secret generic demo-promoter-github -n "$ns" \
  --from-file="githubAppPrivateKey=$key" --dry-run=client -o yaml | "$cli" apply -f -
echo "Repository read/write and Promoter credentials configured."
