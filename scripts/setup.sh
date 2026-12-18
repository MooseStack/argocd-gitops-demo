#!/usr/bin/env bash
# Render settings and install the base demo on the selected cluster.
set -euo pipefail
((BASH_VERSINFO[0] >= 4)) || { echo 'Setup requires Bash 4 or newer.' >&2; exit 1; }
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"
if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
  echo 'Usage: bash scripts/setup.sh [--config FILE] [--with-notifications] [--with-image-updater] [--with-promoter] [--with-rollouts] [--demo-prereqs] [--enable-impersonation] [--enable-openshift-console-plugin] [--github-key FILE] [render.sh options]'
  echo 'Uses demo.local.yaml when present. Unconfigured repo/revision default to origin/current branch.'
  echo 'Optional flags install controllers, wait for readiness, or explicitly enable global impersonation.'
  echo '--enable-openshift-console-plugin enables the GitOps console plugin on OpenShift.'
  echo 'Configured GitHub App IDs load --github-key (default .demo-secrets/github-app.pem).'
  echo 'Checks tools, renders settings, and reuses or installs Argo CD. Add --demo-prereqs to run demo.sh run prereqs after setup.'
  exit 0
fi
for dependency in git helm jq curl; do
  command -v "$dependency" >/dev/null || { echo "Missing required command: $dependency" >&2; exit 1; }
done
install_options=()
demo_prereqs=false
github_key=.demo-secrets/github-app.pem
github_key_explicit=false
args=()
while (($#)); do
  case "$1" in
    --with-notifications|--with-image-updater|--with-promoter|--with-rollouts|--enable-impersonation|--enable-openshift-console-plugin) install_options+=("$1"); shift;;
    --demo-prereqs) demo_prereqs=true; shift;;
    --github-key) github_key=${2:?Missing GitHub App private-key file}; github_key_explicit=true; shift 2;;
    *) args+=("$1"); shift;;
  esac
done
has_config=false
for option in "${args[@]}"; do [[ "$option" != --config ]] || has_config=true; done
if ! $has_config && [[ -f demo.local.yaml ]]; then args=(--config demo.local.yaml "${args[@]}"); fi
profile='{}'
for ((index=0; index<${#args[@]}; index++)); do
  if [[ "${args[$index]}" == --config ]]; then
    profile=$(bash scripts/yaml.sh json < "${args[$((index+1))]:?Missing config file}" | jq -ce '.[0]')
  fi
done
for setting in repo_url revision; do
  option=--${setting//_/-}
  configured=false
  if jq -e --arg key "$setting" 'has($key)' <<< "$profile" >/dev/null; then configured=true; fi
  for argument in "${args[@]}"; do [[ "$argument" != "$option" ]] || configured=true; done
  if ! $configured; then
    if [[ "$setting" == repo_url ]]; then
      value=$(git remote get-url origin) || { echo 'Set --repo-url or configure an origin remote.' >&2; exit 1; }
      # A public HTTPS URL works for cluster fetches even when the local remote uses SSH.
      if [[ "$value" == git@github.com:* ]]; then value=https://github.com/${value#git@github.com:}; fi
      if [[ "$value" == ssh://git@github.com/* ]]; then value=https://github.com/${value#ssh://git@github.com/}; fi
      [[ "$value" == https://* || "$value" == ssh://* || "$value" == git@* ]] || {
        echo 'Origin is local or unsupported; set --repo-url to a cluster-accessible Git URL.' >&2; exit 1;
      }
    else
      value=$(git symbolic-ref --quiet --short HEAD) || { echo 'Detached HEAD: set --revision to a pushed branch or commit.' >&2; exit 1; }
    fi
    args+=("$option" "$value")
  fi
done
output=rendered
for ((index=0; index<${#args[@]}; index++)); do
  if [[ "${args[$index]}" == --output ]]; then output=${args[$((index+1))]:?Missing output directory}; fi
done
bash scripts/render.sh "${args[@]}"
app_id=$(jq -r .github_app_id "$output/settings.json")
installation_id=$(jq -r .github_installation_id "$output/settings.json")
configure_github=false
if [[ "$app_id" != 0 || "$installation_id" != 0 ]] || $github_key_explicit; then
  [[ "$app_id" != 0 && "$installation_id" != 0 && -r "$github_key" ]] || {
    echo 'GitHub credentials need both App IDs and a readable --github-key file (default .demo-secrets/github-app.pem).' >&2; exit 1;
  }
  configure_github=true
fi
platform=$(jq -er .platform "$output/settings.json")
if [[ "$platform" != openshift && " ${install_options[*]} " == *' --enable-openshift-console-plugin '* ]]; then
  echo '--enable-openshift-console-plugin requires the openshift platform.' >&2
  exit 1
fi
ns=$(jq -er .namespace "$output/settings.json")
instance=$(jq -er .instance "$output/settings.json")
cli=${KUBECTL:-}
if [[ -z "$cli" ]]; then
  if [[ "$platform" == openshift ]]; then cli=oc; else cli=kubectl; fi
fi
command -v "$cli" >/dev/null || { echo "Missing required command: $cli" >&2; exit 1; }
"$cli" config current-context
"$cli" auth can-i get namespaces --quiet
target_explicit=false
[[ ! -f "$output/.discovered-target.json" ]] || target_explicit=true
for ((index=0; index<${#args[@]}; index++)); do
  case "${args[$index]}" in
    --namespace|--instance) target_explicit=true;;
    --config)
      if bash scripts/yaml.sh json < "${args[$((index+1))]}" | jq -e '.[0] | has("namespace") or has("instance")' >/dev/null; then
        target_explicit=true
      fi;;
  esac
done
select_existing() {
  local candidates=$1 count
  count=$(jq 'length' <<< "$candidates")
  if ((count > 1)); then
    echo 'Multiple Argo CD installations found. Set namespace (and instance on OpenShift) in demo.local.yaml.' >&2
    jq -r '.[] | "  " + .namespace + "/" + .instance' <<< "$candidates" >&2
    exit 1
  elif ((count == 1)); then
    ns=$(jq -r '.[0].namespace' <<< "$candidates")
    instance=$(jq -r '.[0].instance' <<< "$candidates")
    echo "Using existing Argo CD: $ns/$instance"
    bash scripts/render.sh "${args[@]}" --namespace "$ns" --instance "$instance"
    jq '{platform,namespace,instance}' "$output/settings.json" > "$output/.discovered-target.json"
  fi
}
if [[ "$platform" == kubernetes ]] && ! $target_explicit; then
  servers=$("$cli" get deployments -A -l app.kubernetes.io/name=argocd-server -o json)
  select_existing "$(jq '[.items[] | {namespace:.metadata.namespace, instance:"argocd"}]' <<< "$servers")"
fi
if [[ "$platform" == openshift ]]; then
  # Reuse an existing subscription, including installations in another namespace.
  subscriptions=$("$cli" get subscriptions.operators.coreos.com -A -o json)
  count=$(jq '[.items[] | select(.spec.name == "openshift-gitops-operator")] | length' <<< "$subscriptions")
  if ((count > 1)); then
    echo 'Multiple GitOps subscriptions found; resolve them before setup. See docs/2-install.md.' >&2
    exit 1
  elif ((count == 0)); then
    channels=$("$cli" get packagemanifest openshift-gitops-operator -n openshift-marketplace -o jsonpath='{.status.channels[*].name}')
    [[ " $channels " == *' gitops-1.22 '* ]] || { echo 'Catalog does not offer gitops-1.22. See docs/2-install.md.' >&2; exit 1; }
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
  if ! $target_explicit; then
    instances=$("$cli" get argocd -A -o json)
    select_existing "$(jq '[.items[] | {namespace:.metadata.namespace, instance:.metadata.name}]' <<< "$instances")"
  fi
  if [[ "$ns" == openshift-gitops && "$instance" == openshift-gitops ]]; then
    "$cli" wait --for=create "argocd/$instance" -n "$ns" --timeout=300s
  fi
fi
bash scripts/install.sh "$platform" "$output" "${install_options[@]}"
if $configure_github; then bash scripts/configure-github.sh "$output" "$github_key"; fi
if [[ "$platform" == openshift ]]; then
  host=$("$cli" get route "$instance-server" -n "$ns" -o jsonpath='{.spec.host}')
  echo "Argo CD: https://$host"
  echo "Login: admin, or your configured OpenShift login."
  echo "Admin password: $cli extract secret/$instance-cluster -n $ns --keys=admin.password --to=-"
else
  echo "Argo CD UI: use the external Route/Ingress hostname configured for svc/argocd-server in $ns."
  echo "Inspect Ingress hosts: $cli get ingress -n $ns"
  echo "Login: use your existing credentials; for a new install: argocd admin initial-password -n $ns"
fi
if $demo_prereqs; then
  bash scripts/demo.sh run prereqs --output "$output"
else
  echo "Next: bash scripts/demo.sh run prereqs --output $output"
fi
echo "Labs: bash scripts/demo.sh basic --output $output"
echo "Then: bash scripts/demo.sh observe applicationsets --output $output"
echo "Page: bash scripts/demo.sh page --output $output"
