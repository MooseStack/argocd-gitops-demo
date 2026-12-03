#!/usr/bin/env bash
# Contract checks for shell rendering, platform boundaries, and chart behavior.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
read_yaml() { bash scripts/yaml.sh json < "$1"; }
for platform in kubernetes openshift; do
  if [[ "$platform" == openshift ]]; then expected_ns=openshift-gitops; else expected_ns=argocd; fi
  defaults=$work/$platform-defaults
  bash scripts/render.sh --platform "$platform" --output "$defaults"
  jq -e --arg ns "$expected_ns" '.namespace == $ns' "$defaults/settings.json" >/dev/null
  read_yaml "$defaults/tracking.yaml" | jq -e --arg ns "$expected_ns" '.[0].metadata.namespace == $ns' >/dev/null
  read_yaml "$defaults/core.yaml" | jq -e --arg ns "$expected_ns" '
    all(.[]; if .kind == "RoleBinding" then all(.subjects[]; .namespace == $ns) else true end)' >/dev/null
  if [[ "$platform" == openshift ]]; then
    read_yaml "$defaults/install/argocd.yaml" | jq -e '.[0].metadata.namespace == "openshift-gitops"' >/dev/null
  fi
  out=$work/$platform
  repo='https://github.com/example/demo.git?quote="yes"&x=1'
  bash scripts/render.sh --platform "$platform" --namespace custom-argocd --instance custom \
    --repo-url "$repo" --revision feature/demo --gpg-key-id 0123456789ABCDEF \
    --github-app-id 123 --github-installation-id 456 --output "$out"
  [[ -f "$out/core.yaml" && ! -d "$out/core" ]]
  [[ ! -e "$out/install/subscription.yaml" && ! -e "$out/install/rollout.yaml" ]]
  for file in "$out"/*.yaml; do read_yaml "$file"; done | jq -s 'add' > "$work/all.json"
  jq -e --arg repo "$repo" '
    . as $all | [.[] | select(.kind == "AppProject")] as $projects |
    all(.[]; if .kind == "Application" then
      .spec as $app | $projects[] | select(.metadata.name == $app.project) |
      (.spec.destinations | index($app.destination)) != null and
      (.spec.sourceRepos | index($repo)) != null and
      ($app.source // $app.sourceHydrator.drySource).repoURL == $repo
    else true end)' "$work/all.json" >/dev/null
  while IFS= read -r source; do [[ -d "$source" ]]; done < <(jq -r '.[] | select(.kind == "Application") | (.spec.source // .spec.sourceHydrator.drySource).path' "$work/all.json")
  read_yaml "$out/core.yaml" | jq -e --arg platform "$platform" '
    all(.[]; if .kind == "Namespace" then
      if .metadata.name == "demo-team" or $platform == "kubernetes" then
        (.metadata.labels | has("argocd.argoproj.io/managed-by") | not)
      else .metadata.labels["argocd.argoproj.io/managed-by"] == "custom-argocd" end
    elif .kind == "RoleBinding" then all(.subjects[]; .namespace == "custom-argocd") else true end)' >/dev/null
  read_yaml "$out/applicationsets.yaml" | jq -e --arg repo "$repo" '
    .[0].spec | (.strategy.rollingSync.steps | length) == 3 and .template.spec.source.path == "apps/argocd-gitops-demo" and
    (.template.spec | has("syncPolicy") | not) and .template.metadata.name == "demo-{{ .env }}" and
    .template.spec.source.repoURL == $repo and .template.spec.source.targetRevision == "feature/demo"' >/dev/null
  read_yaml "$out/impersonation.yaml" | jq -e '
    any(.[]; .kind == "AppProject" and (.spec.namespaceResourceWhitelist | index({group:"",kind:"ServiceAccount"})) != null) and
    any(.[]; .kind == "Role" and .metadata.name == "demo-configmap-writer" and .rules[0].resources == ["configmaps"] and (.rules[0].verbs | index("*") | not))' >/dev/null
  read_yaml "$out/promoter.yaml" | jq -e '
    any(.[]; .kind == "ScmProvider" and .spec.github.appID == 123 and .spec.github.installationID == 456) and
    any(.[]; .kind == "PromotionStrategy" and .spec.environments[-1].autoMerge == false and (.spec | has("orderCommitStatusRef") | not))' >/dev/null
  read_yaml "$out/hydrator.yaml" | jq -e '
    all(.[]; .spec.sourceHydrator as $h | $h.hydrateTo.targetBranch == ($h.syncSource.targetBranch + "-next") and $h.syncSource.path != ".")' >/dev/null
  read_yaml "$out/image-updater.yaml" | jq -e '
    .[] | select(.kind == "ImageUpdater") |
    .spec.namespace == "custom-argocd" and .spec.writeBackConfig.method == "argocd"' >/dev/null
  if [[ "$platform" == openshift ]]; then
    read_yaml "$out/install/argocd.yaml" | jq -e '.[0].metadata.name == "custom" and .[0].metadata.namespace == "custom-argocd"' >/dev/null
    read_yaml "$out/core.yaml" | jq -e 'any(.[]; .subjects[0].name == "custom-argocd-application-controller")' >/dev/null
  else
    read_yaml "$out/core.yaml" | jq -e 'any(.[]; .subjects[0].name == "argocd-application-controller")' >/dev/null
  fi
done
cat > "$work/profile.yaml" <<'YAML'
platform: kubernetes
repo_url: https://github.com/example/profile.git
namespace: profile-argocd
revision: profile-branch
github_app_id: 123
YAML
bash scripts/render.sh --namespace flag-wins --config "$work/profile.yaml" --output "$work/profile"
jq -e '.platform == "kubernetes" and .namespace == "flag-wins" and .revision == "profile-branch" and .github_app_id == 123' "$work/profile/settings.json" >/dev/null
cp "$work/profile/settings.json" "$work/settings-before.json"
if bash scripts/render.sh --platform openshift --output "$work/profile"; then exit 1; fi
cmp "$work/settings-before.json" "$work/profile/settings.json"
printf 'namespce: typo\n' > "$work/bad-profile.yaml"
if bash scripts/render.sh --config "$work/bad-profile.yaml" --output "$work/invalid-profile"; then exit 1; fi
[[ ! -e "$work/invalid-profile/settings.json" ]]
# Exercise shortcuts without a cluster, including stopping on a failed dry-run.
cat > "$work/cluster-cli" <<'BASH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DEMO_TEST_LOG"
if [[ "$*" == *--dry-run=server* && "${DEMO_TEST_FAIL:-0}" == 1 ]]; then exit 1; fi
BASH
chmod +x "$work/cluster-cli"
export KUBECTL="$work/cluster-cli" DEMO_TEST_LOG="$work/commands"
bash scripts/demo.sh list | sort > "$work/labs"
[[ $(wc -l < "$work/labs") == 10 ]]
bash scripts/demo.sh apply tracking --output "$work/profile"
[[ $(wc -l < "$DEMO_TEST_LOG") == 3 ]]
sed -n '2p' "$DEMO_TEST_LOG" | grep -q 'apply --dry-run=server'
sed -n '3p' "$DEMO_TEST_LOG" | grep -q '^apply -f'
: > "$DEMO_TEST_LOG"
if DEMO_TEST_FAIL=1 bash scripts/demo.sh apply tracking --output "$work/profile"; then exit 1; fi
[[ $(wc -l < "$DEMO_TEST_LOG") == 2 ]]
if bash scripts/demo.sh apply ../tracking --output "$work/profile"; then exit 1; fi
unset KUBECTL DEMO_TEST_LOG
cat <<'YAML' | bash scripts/namespace-install.sh tenant-argocd | jq -e '
  .items[0].subjects[0].namespace == "tenant-argocd" and (.items[0].subjects[1] | has("namespace") | not) and
  .items[1].metadata.namespace == "tenant-argocd" and .items[1].data["argocd.namespace"] == "tenant-argocd"' >/dev/null
kind: ClusterRoleBinding
subjects:
- kind: ServiceAccount
  namespace: argocd
  name: argocd-server
- kind: Group
  name: example-group
---
kind: ConfigMap
metadata:
  name: argocd-image-updater-config
  namespace: argocd
YAML
if bash scripts/render.sh --namespace '../invalid' --output "$work/invalid"; then exit 1; fi
helm template contract apps/argocd-gitops-demo -f apps/argocd-gitops-demo/env/10-common.yaml -f apps/argocd-gitops-demo/env/20-demo.yaml |
  bash scripts/yaml.sh json | jq -e '
    any(.[]; .kind == "Deployment" and .spec.template.spec.securityContext.runAsNonRoot == true and (.spec.template.spec.securityContext | has("runAsUser") | not)) and
    any(.[]; .kind == "ConfigMap" and (.data["index.html"] | contains("glob-values")))' >/dev/null
helm lint apps/argocd-gitops-demo
# Every page input must change the pod checksum, including image and environment.
page_checksum() {
  helm template contract apps/argocd-gitops-demo "$@" | bash scripts/yaml.sh json |
    jq -er '.[] | select(.kind == "Deployment") | .spec.template.metadata.annotations["checksum/page"]'
}
checksum=$(page_checksum)
[[ "$checksum" != "$(page_checksum --set environment=stage)" ]]
[[ "$checksum" != "$(page_checksum --set-string image.tag=1.27.1)" ]]
echo 'Shell contract checks passed.'
