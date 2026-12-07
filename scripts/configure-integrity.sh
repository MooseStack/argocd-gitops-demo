#!/usr/bin/env bash
# Prepare a local signing key and trust only its public key in Argo CD.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"
if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
  echo 'Usage: bash scripts/configure-integrity.sh [render.sh options]'
  echo 'Uses demo.local.yaml when present. Requires an Argo CD admin CLI login.'
  echo 'Reuses --gpg-key-id, a profile key, or the key saved in the output directory.'
  echo 'Otherwise creates a passwordless demo signing key valid for one day.'
  exit 0
fi
for dependency in gpg argocd helm jq; do
  command -v "$dependency" >/dev/null || { echo "Missing required command: $dependency" >&2; exit 1; }
done
args=("$@")
output=rendered
has_config=false
for ((index=0; index<${#args[@]}; index++)); do
  case "${args[$index]}" in
    --config) has_config=true;;
    --output) output=${args[$((index+1))]:?Missing output directory};;
  esac
done
if ! $has_config && [[ -f demo.local.yaml ]]; then args=(--config demo.local.yaml "${args[@]}"); fi
# Fail before creating a key if the CLI is not logged in.
argocd account get-user-info >/dev/null
bash scripts/render.sh "${args[@]}" --output "$output"
key=$(jq -er .gpg_key_id "$output/settings.json")
rendered_key=$key
if [[ "$key" == CHANGE_ME ]]; then
  status=$(gpg --batch --status-fd 1 --pinentry-mode loopback --passphrase '' \
    --quick-generate-key "GitOps Demo $(date +%s)-$$ <gitops-demo@example.test>" rsa3072 sign 1d)
  key=$(awk '$2 == "KEY_CREATED" {print $4}' <<< "$status")
  [[ "$key" =~ ^[0-9A-Fa-f]{40}$ ]] || { echo 'Could not identify the generated signing key.' >&2; exit 1; }
fi
# Require a usable primary signing key; passphrase-protected keys stay interactive when signing.
key=$(gpg --batch --with-colons --list-secret-keys "$key" | awk -F: -v now="$(date +%s)" '
  $1 == "sec" { usable = $2 != "r" && $2 != "e" && $2 != "d" && $15 != "#" && ($7 == "" || $7 == 0 || $7 > now) && $12 ~ /s/ }
  $1 == "fpr" && usable { fingerprint=$10; count++; usable=0 }
  END { if (count == 1) print fingerprint }')
[[ -n "$key" ]] || { echo 'Select an unexpired local signing key with --gpg-key-id ID.' >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
gpg --armor --export "$key" > "$work/public.asc"
argocd gpg add --from "$work/public.asc"
# Argo CD policies use the long key ID reported by Git signature verification.
key=${key: -16}
# Save only the public key ID; later renders/setup reuse it in this output directory.
printf '%s\n' "$key" > "$output/.integrity-key-id"
if [[ "$key" != "$rendered_key" ]]; then
  bash scripts/render.sh "${args[@]}" --output "$output" --gpg-key-id "$key"
fi
printf 'Source integrity ready. In the signing clone, run: export SIGNING_KEY=%s\n' "$key"
