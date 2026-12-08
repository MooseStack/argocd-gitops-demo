#!/usr/bin/env bash
# Exercise setup ordering and platform boundaries without contacting a cluster.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
cat > "$work/bin/oc" <<'BASH'
#!/usr/bin/env bash
set -eu
printf '%s\n' "$*" >> "$SETUP_TEST_LOG"
if [[ "$1" == whoami ]]; then echo presenter; exit 0; fi
if [[ "$1 $2" == 'config current-context' ]]; then : > "$SETUP_TEST_LOG.namespaces"; fi
if [[ " $* " == *' -f - '* ]]; then
  manifest=$(cat)
  if [[ -n "${SETUP_TEST_MANIFEST:-}" ]]; then printf '%s\n' "$manifest" > "$SETUP_TEST_MANIFEST"; fi
  if jq -e '.kind == "List" and any(.items[]; .kind == "Namespace")' <<< "$manifest" >/dev/null 2>&1; then
    jq -e '.items | length == 3 and all(.[]; .kind == "Namespace" and
      .metadata.labels["demo.gitops/part-of"] == "argocd-gitops-demo")' <<< "$manifest" >/dev/null
    jq -r '.items[].metadata.name' <<< "$manifest" >> "$SETUP_TEST_LOG.namespaces"
  fi
fi
# Model a fresh cluster: enabling namespace watchers before their namespaces exist fails.
if [[ "$1 $2" == 'patch argocd' || "$1 $2" == 'patch cm' ||
      ( "$1 $2" == 'apply -f' && "$3" == */argocd.json ) ]]; then
  for namespace in demo-team demo-notifications demo-image-updater; do
    if ! grep -qx "$namespace" "$SETUP_TEST_LOG.namespaces"; then
      echo "Namespace $namespace is missing before controller configuration" >&2
      exit 1
    fi
  done
fi
if [[ "$1" == rollout && "${SETUP_TEST_ROLLOUT_FAIL:-0}" == 1 ]]; then exit 1; fi
if [[ "$1 $2" == 'auth can-i' && "${SETUP_TEST_AUTH:-yes}" == no ]]; then exit 1; fi
if [[ "$1 $2" == 'explain appproject.spec.sourceIntegrity' && "${SETUP_TEST_OLD:-0}" == 1 ]]; then exit 1; fi
ns=argocd
args=("$@")
for ((i=0; i<${#args[@]}; i++)); do
  if [[ "${args[$i]}" == -n ]]; then ns=${args[$((i+1))]}; fi
done
case "$1 $2" in
  'api-resources -o')
    if [[ "${SETUP_TEST_ORPHAN_APIS:-0}" == 1 ]]; then echo applications.argoproj.io; fi
    if [[ "${SETUP_TEST_ADDON_APIS:-0}" == 1 ]]; then echo imageupdaters.argocd-image-updater.argoproj.io; echo promotionstrategies.promoter.argoproj.io; fi
    if [[ "${SETUP_TEST_ROLLOUT_APIS:-0}" == 1 ]]; then echo rollouts.argoproj.io; fi;;
  'get namespace')
    if [[ "${SETUP_TEST_COLLISION:-0}" == 1 ]]; then echo '{"metadata":{"labels":{}}}'; fi;;
  'get subscriptions.operators.coreos.com')
    if [[ "${SETUP_TEST_EXISTING:-0}" == 1 ]]; then
      echo '{"items":[{"metadata":{"name":"existing-gitops","namespace":"custom-operators"},"spec":{"name":"openshift-gitops-operator"}}]}'
    else echo '{"items":[]}'; fi;;
  'get packagemanifest') echo gitops-1.22;;
  'get subscription') echo openshift-gitops-operator.v1.22.5;;
  'get console.operator.openshift.io')
    jq -n --argjson plugins "${SETUP_TEST_PLUGINS:-[\"existing-plugin\"]}" \
      '{metadata:{resourceVersion:"42"},spec:{plugins:$plugins}}';;
  'get argocd')
    if [[ "${SETUP_TEST_NEW_INSTANCE:-0}" == 1 ]]; then
      if [[ "$3" == -n ]]; then echo '{"items":[]}'; else exit 1; fi
      exit 0
    fi
    if [[ "$3" == -A || "$3" == -n ]]; then
      printf '{"items":[{"metadata":{"name":"openshift-gitops","namespace":"openshift-gitops"}}]}\n'
    else
      jq -n --arg uid "${SETUP_TEST_UID:-setup-test}" '{apiVersion:"argoproj.io/v1beta1",kind:"ArgoCD",metadata:{name:"openshift-gitops",namespace:"openshift-gitops",uid:$uid},spec:{notifications:{enabled:false},imageUpdater:{enabled:false},sourceHydrator:{enabled:false}}}'
    fi;;
  'get rolloutmanagers')
    if [[ -n "${SETUP_TEST_MANAGERS:-}" ]]; then printf '%s\n' "$SETUP_TEST_MANAGERS"; else echo '{"items":[]}'; fi;;
  'get deployments')
    if [[ " $* " == *' app.kubernetes.io/name=argo-rollouts '* ]]; then
      if [[ -n "${SETUP_TEST_ROLLOUT_CONTROLLERS:-}" ]]; then printf '%s\n' "$SETUP_TEST_ROLLOUT_CONTROLLERS"; else echo '{"items":[]}'; fi
      exit 0
    fi
    if [[ "${SETUP_TEST_KUBE_EXISTING:-0}" == 1 ]]; then
      if [[ "${SETUP_TEST_MULTIPLE:-0}" == 1 ]]; then
        echo '{"items":[{"metadata":{"namespace":"existing-argocd"}},{"metadata":{"namespace":"other-argocd"}}]}'
      else echo '{"items":[{"metadata":{"namespace":"existing-argocd"}}]}'; fi
    else echo '{"items":[]}'; fi;;
  'get deployment')
    if [[ "$3" == argocd-image-updater-controller || "$3" == promoter-controller-manager ]]; then
      if [[ "${SETUP_TEST_ADDONS_EXISTING:-0}" == 1 ]]; then echo "deployment.apps/$3"; fi
      exit 0
    fi
    if [[ "${SETUP_TEST_KUBE_EXISTING:-0}" == 1 ]]; then
      if [[ "${SETUP_TEST_OPERATOR:-0}" == 1 ]]; then
        echo '{"metadata":{"ownerReferences":[{"kind":"ArgoCD"}]}}'
      else echo '{"metadata":{"name":"argocd-server","uid":"server-uid"}}'; fi
    fi;;
  'get statefulset') echo statefulset.apps/argocd-application-controller;;
  'get cm')
    tracking=annotation
    [[ "${SETUP_TEST_LABEL:-0}" != 1 ]] || tracking=label
    printf '{"metadata":{"name":"%s","namespace":"%s","uid":"%s-uid"},"data":{"application.namespaces":"existing-team","applicationsetcontroller.namespaces":"existing-team","application.resourceTrackingMethod":"%s","application.sync.impersonation.enabled":"false","applicationsetcontroller.enable.scm.providers":"true","unrelated":"keep"}}\n' "$3" "$ns" "$3" "$tracking";;
  'patch cm'|'patch argocd'|'patch console.operator.openshift.io')
    if [[ -n "${SETUP_TEST_PATCHES:-}" ]]; then
      name=$3
      while (($#)); do
        if [[ "$1" == --patch-file ]]; then cp "$2" "$SETUP_TEST_PATCHES/$name.json"; break; fi
        shift
      done
    fi;;
  'get route') echo argocd.example.test;;
esac
BASH
cp "$work/bin/oc" "$work/bin/kubectl"
cat > "$work/bin/curl" <<'BASH'
#!/usr/bin/env bash
printf 'download %s\n' "$*" >> "$SETUP_TEST_LOG"
printf 'apiVersion: v1\nkind: ConfigMap\nmetadata:\n  name: upstream-test\n  namespace: argocd\n'
BASH
chmod +x "$work/bin/oc" "$work/bin/kubectl" "$work/bin/curl"
export PATH="$work/bin:$PATH" SETUP_TEST_LOG="$work/commands"
unset KUBECTL
bash scripts/setup.sh --platform openshift --output "$work/openshift" > "$work/openshift.log"
if grep -q '^apply .*core.yaml' "$SETUP_TEST_LOG"; then exit 1; fi
grep -q '^apply --dry-run=server -f install/openshift/subscription.yaml$' "$SETUP_TEST_LOG"
grep -q '^wait csv/openshift-gitops-operator.v1.22.5 -n openshift-operators' "$SETUP_TEST_LOG"
grep -q '^patch argocd openshift-gitops ' "$SETUP_TEST_LOG"
grep -q 'https://argocd.example.test' "$work/openshift.log"
if grep -q 'console.operator.openshift.io\|consoleplugin.console.openshift.io' "$SETUP_TEST_LOG"; then exit 1; fi
[[ $(grep -n '^wait csv/' "$SETUP_TEST_LOG" | cut -d: -f1) -lt $(grep -n '^patch argocd ' "$SETUP_TEST_LOG" | cut -d: -f1) ]]
# A new custom Operator instance also needs its watched namespaces before creation.
bash scripts/render.sh --platform openshift --namespace custom-argocd --instance custom --output "$work/new-instance" > /dev/null
SETUP_TEST_NEW_INSTANCE=1 bash scripts/install.sh openshift "$work/new-instance" --with-notifications --with-image-updater > /dev/null
: > "$SETUP_TEST_LOG"
SETUP_TEST_EXISTING=1 bash scripts/setup.sh --platform openshift --output "$work/openshift" > /dev/null
if grep -q 'apply .*subscription.yaml' "$SETUP_TEST_LOG"; then exit 1; fi
grep -q '^wait subscription/existing-gitops -n custom-operators' "$SETUP_TEST_LOG"
# Recreated instances replace stale backups and continue in the same output directory.
mkdir "$work/recovery-patches"
touch "$work/openshift/.cleanup/console-plugin-added"
: > "$SETUP_TEST_LOG"
SETUP_TEST_EXISTING=1 SETUP_TEST_UID=recreated-instance SETUP_TEST_PATCHES="$work/recovery-patches" bash scripts/setup.sh --platform openshift --with-notifications --with-image-updater --output "$work/openshift" > "$work/recreated.log"
grep -q 'Replacing saved settings from another Argo CD instance' "$work/recreated.log"
jq -e '.metadata.uid == "recreated-instance" and .spec.notifications.enabled == false' "$work/openshift/.cleanup/argocd-before.json" >/dev/null
jq -e '.spec.notifications.enabled and .spec.imageUpdater.enabled and .spec.sourceHydrator.enabled' "$work/recovery-patches/openshift-gitops.json" >/dev/null
[[ ! -f "$work/openshift/.cleanup/console-plugin-added" ]]
# Same-instance reruns retain the original baseline, including settings changed since.
jq '.spec.notifications.enabled = true' "$work/openshift/.cleanup/argocd-before.json" > "$work/edited-backup.json"
cp "$work/edited-backup.json" "$work/openshift/.cleanup/argocd-before.json"
touch "$work/openshift/.cleanup/console-plugin-added"
SETUP_TEST_EXISTING=1 SETUP_TEST_UID=recreated-instance bash scripts/setup.sh --platform openshift --with-notifications --output "$work/openshift" > /dev/null
cmp "$work/edited-backup.json" "$work/openshift/.cleanup/argocd-before.json"
[[ -f "$work/openshift/.cleanup/console-plugin-added" ]]
: > "$SETUP_TEST_LOG"
bash scripts/setup.sh --platform kubernetes --output "$work/kubernetes" > "$work/kubernetes.log"
if grep -q '^apply .*core.yaml' "$SETUP_TEST_LOG"; then exit 1; fi
grep -q 'download .*v3.5.0/manifests/install-with-hydrator.yaml' "$SETUP_TEST_LOG"
grep -q '^apply --server-side -n argocd -f -$' "$SETUP_TEST_LOG"
grep -q 'external Route/Ingress hostname' "$work/kubernetes.log"
if grep -q 'subscription\|packagemanifest\|^get argocd\|^get route' "$SETUP_TEST_LOG"; then exit 1; fi
# Reuse a discovered upstream instance; never download/apply its install bundle.
mkdir "$work/patches"
: > "$SETUP_TEST_LOG"
SETUP_TEST_KUBE_EXISTING=1 SETUP_TEST_PATCHES="$work/patches" bash scripts/setup.sh --platform kubernetes --output "$work/reuse" > "$work/reuse.log"
jq -e '.namespace == "existing-argocd"' "$work/reuse/settings.json" >/dev/null
if grep -q '^download\|^apply --server-side' "$SETUP_TEST_LOG"; then exit 1; fi
jq -e '.data == {}' "$work/patches/argocd-cm.json" >/dev/null
jq -e '.data["application.namespaces"] == "demo-image-updater,demo-notifications,demo-team,existing-team" and
  .data["applicationsetcontroller.namespaces"] == "demo-image-updater,demo-team,existing-team" and
  (.data | has("applicationsetcontroller.enable.scm.providers") | not)' "$work/patches/argocd-cmd-params-cm.json" >/dev/null
jq -e '.data.unrelated == "keep" and .data["application.sync.impersonation.enabled"] == "false"' "$work/reuse/.cleanup/argocd-cm-before.json" >/dev/null
# Later re-renders keep the discovered instance instead of returning to defaults.
bash scripts/render.sh --platform kubernetes --output "$work/reuse" > /dev/null
jq -e '.namespace == "existing-argocd"' "$work/reuse/settings.json" >/dev/null
# Explicit profiles must win over cluster-wide discovery.
: > "$SETUP_TEST_LOG"
SETUP_TEST_KUBE_EXISTING=1 bash scripts/setup.sh --platform kubernetes --namespace chosen-argocd --output "$work/chosen" > /dev/null
jq -e '.namespace == "chosen-argocd"' "$work/chosen/settings.json" >/dev/null
if grep -q '^get deployments -A' "$SETUP_TEST_LOG"; then exit 1; fi
cat > "$work/chosen-profile.yaml" <<'YAML'
platform: kubernetes
namespace: profile-argocd
YAML
: > "$SETUP_TEST_LOG"
SETUP_TEST_KUBE_EXISTING=1 SETUP_TEST_MULTIPLE=1 bash scripts/setup.sh --config "$work/chosen-profile.yaml" --output "$work/chosen-profile" > /dev/null
jq -e '.namespace == "profile-argocd"' "$work/chosen-profile/settings.json" >/dev/null
if grep -q '^get deployments -A' "$SETUP_TEST_LOG"; then exit 1; fi
# Incompatible reuse never falls back to reinstalling or changing global tracking.
for mode in OPERATOR LABEL OLD; do
  : > "$SETUP_TEST_LOG"
  if env SETUP_TEST_KUBE_EXISTING=1 "SETUP_TEST_$mode=1" bash scripts/setup.sh --platform kubernetes --output "$work/rejected-$mode" > /dev/null 2>&1; then exit 1; fi
  if grep -q '^download\|^apply --server-side\|^patch ' "$SETUP_TEST_LOG"; then exit 1; fi
done
# Ambiguous discovery and unrelated demo namespace collisions stop before writes.
: > "$SETUP_TEST_LOG"
if SETUP_TEST_KUBE_EXISTING=1 SETUP_TEST_MULTIPLE=1 bash scripts/setup.sh --platform kubernetes --output "$work/multiple" > /dev/null 2>&1; then exit 1; fi
if grep -q '^apply\|^patch\|^create' "$SETUP_TEST_LOG"; then exit 1; fi
: > "$SETUP_TEST_LOG"
if SETUP_TEST_COLLISION=1 bash scripts/setup.sh --platform kubernetes --output "$work/collision" > /dev/null 2>&1; then exit 1; fi
if grep -q '^apply\|^patch\|^create' "$SETUP_TEST_LOG"; then exit 1; fi
: > "$SETUP_TEST_LOG"
if SETUP_TEST_ORPHAN_APIS=1 bash scripts/setup.sh --platform kubernetes --output "$work/orphan-apis" > /dev/null 2>&1; then exit 1; fi
if grep -q '^download\|^apply --server-side\|^patch ' "$SETUP_TEST_LOG"; then exit 1; fi
: > "$SETUP_TEST_LOG"
if SETUP_TEST_AUTH=no bash scripts/setup.sh --platform openshift --output "$work/openshift" > /dev/null; then exit 1; fi
if grep -q '^apply\|^patch\|^create' "$SETUP_TEST_LOG"; then exit 1; fi
# Explicit impersonation opt-in is applied through the normal backup/restore path.
: > "$SETUP_TEST_LOG"
SETUP_TEST_KUBE_EXISTING=1 SETUP_TEST_PATCHES="$work/patches" bash scripts/setup.sh --platform kubernetes --enable-impersonation --output "$work/impersonation" > /dev/null
jq -e '.data["application.sync.impersonation.enabled"] == "true"' "$work/patches/argocd-cm.json" >/dev/null
jq -e '.data["application.sync.impersonation.enabled"] == "false"' "$work/impersonation/.cleanup/argocd-cm-before.json" >/dev/null
SETUP_TEST_PATCHES="$work/patches" bash scripts/setup.sh --platform openshift --with-notifications --enable-impersonation --enable-openshift-console-plugin --output "$work/openshift" > /dev/null
jq -e '.spec.extraConfig["application.sync.impersonation.enabled"] == "true"' "$work/patches/openshift-gitops.json" >/dev/null
jq -e '.spec.notifications.enabled and .spec.imageUpdater.enabled and .spec.sourceHydrator.enabled' "$work/patches/openshift-gitops.json" >/dev/null
jq -e '.spec.notifications.enabled == false and .spec.imageUpdater.enabled == false' "$work/openshift/.cleanup/argocd-before.json" >/dev/null
grep -q '^rollout status deployment/openshift-gitops-notifications-controller' "$SETUP_TEST_LOG"
# Console opt-in preserves plugins and records only additions made by this install.
jq -e '.metadata.resourceVersion == "42" and .spec.plugins == ["existing-plugin","gitops-plugin"]' "$work/patches/cluster.json" >/dev/null
[[ -f "$work/openshift/.cleanup/console-plugin-added" ]]
grep -q '^wait --for=create consoleplugin.console.openshift.io/gitops-plugin' "$SETUP_TEST_LOG"
rm -f "$work/openshift/.cleanup/console-plugin-added"
: > "$SETUP_TEST_LOG"
SETUP_TEST_PLUGINS='["existing-plugin","gitops-plugin"]' bash scripts/install.sh openshift "$work/openshift" --enable-openshift-console-plugin > /dev/null
if grep -q '^patch console.operator.openshift.io' "$SETUP_TEST_LOG"; then exit 1; fi
[[ ! -f "$work/openshift/.cleanup/console-plugin-added" ]]
SETUP_TEST_PLUGINS=null SETUP_TEST_PATCHES="$work/patches" bash scripts/install.sh openshift "$work/openshift" --enable-openshift-console-plugin > /dev/null
jq -e '.spec.plugins == ["gitops-plugin"]' "$work/patches/cluster.json" >/dev/null
: > "$SETUP_TEST_LOG"
if bash scripts/install.sh kubernetes "$work/kubernetes" --enable-openshift-console-plugin > /dev/null 2>&1; then exit 1; fi
[[ ! -s "$SETUP_TEST_LOG" ]]
if bash scripts/setup.sh --platform kubernetes --output "$work/kubernetes" --enable-openshift-console-plugin > /dev/null 2>&1; then exit 1; fi
[[ ! -s "$SETUP_TEST_LOG" ]]
# Optional controllers install and wait on Kubernetes; a rerun reuses them.
: > "$SETUP_TEST_LOG"
bash scripts/setup.sh --platform kubernetes --with-notifications --with-image-updater --with-promoter --output "$work/addons" > /dev/null
grep -q '^rollout status -n argocd deployment/argocd-notifications-controller' "$SETUP_TEST_LOG"
grep -q 'download .*argocd-image-updater/v1.1.0/config/install.yaml' "$SETUP_TEST_LOG"
grep -q '^rollout status deployment/argocd-image-updater-controller -n argocd' "$SETUP_TEST_LOG"
grep -q '^apply --server-side -f .*v0.35.0/install-without-ui.yaml' "$SETUP_TEST_LOG"
grep -q '^rollout status deployment/promoter-controller-manager -n promoter-system' "$SETUP_TEST_LOG"
: > "$SETUP_TEST_LOG"
SETUP_TEST_ADDONS_EXISTING=1 bash scripts/install-addons.sh kubernetes "$work/addons" true true > /dev/null
if grep -q '^download\|^apply ' "$SETUP_TEST_LOG"; then exit 1; fi
# OpenShift uses Operator integration and waits for its service certificate/API.
: > "$SETUP_TEST_LOG"
bash scripts/setup.sh --platform openshift --with-notifications --with-image-updater --with-promoter --output "$work/openshift" > /dev/null
grep -q '^rollout status deployment/openshift-gitops-notifications-controller' "$SETUP_TEST_LOG"
grep -q '^rollout status deployment/openshift-gitops-argocd-image-updater-controller' "$SETUP_TEST_LOG"
grep -q '^annotate service openshift-gitops-promoter-apiserver .*serving-cert-secret-name=openshift-gitops-promoter-apiserver-tls' "$SETUP_TEST_LOG"
grep -q '^wait apiservice/v1alpha1.view.promoter.argoproj.io --for=condition=Available' "$SETUP_TEST_LOG"
if grep -q '^download\|^apply --server-side' "$SETUP_TEST_LOG"; then exit 1; fi
# Readiness errors propagate, and orphan add-on APIs never trigger a reinstall.
: > "$SETUP_TEST_LOG"
if SETUP_TEST_ROLLOUT_FAIL=1 bash scripts/setup.sh --platform openshift --with-notifications --with-image-updater --output "$work/openshift" > /dev/null 2>&1; then exit 1; fi
if grep -q 'rollout status .*image-updater' "$SETUP_TEST_LOG"; then exit 1; fi
: > "$SETUP_TEST_LOG"
if SETUP_TEST_ADDONS_EXISTING=1 SETUP_TEST_ROLLOUT_FAIL=1 bash scripts/install-addons.sh kubernetes "$work/addons" true true > /dev/null 2>&1; then exit 1; fi
if grep -q 'promoter-controller-manager' "$SETUP_TEST_LOG"; then exit 1; fi
for choices in 'true false' 'false true'; do
  : > "$SETUP_TEST_LOG"
  read -r image_choice promoter_choice <<< "$choices"
  if SETUP_TEST_ADDON_APIS=1 bash scripts/install-addons.sh kubernetes "$work/addons" "$image_choice" "$promoter_choice" > /dev/null 2>&1; then exit 1; fi
  if grep -q '^download\|^apply ' "$SETUP_TEST_LOG"; then exit 1; fi
done
# Configured GitHub IDs load Secrets in the discovered namespace, without key contents in argv.
printf 'test-private-key-content\n' > "$work/github.pem"
: > "$SETUP_TEST_LOG"
SETUP_TEST_KUBE_EXISTING=1 bash scripts/setup.sh --platform kubernetes --github-app-id 123 --github-installation-id 456 --github-key "$work/github.pem" --output "$work/github" > /dev/null
grep -q '^create secret generic demo-repository-write -n existing-argocd' "$SETUP_TEST_LOG"
grep -q '^create secret generic demo-promoter-github -n existing-argocd' "$SETUP_TEST_LOG"
if grep -q test-private-key-content "$SETUP_TEST_LOG"; then exit 1; fi
: > "$SETUP_TEST_LOG"
if bash scripts/setup.sh --platform kubernetes --github-app-id 123 --github-key "$work/missing.pem" --output "$work/no-key" > /dev/null 2>&1; then exit 1; fi
if grep -q '^apply\|^patch\|^create' "$SETUP_TEST_LOG"; then exit 1; fi
# Missing profile fields are inferred from Git; explicit settings still win.
cat > "$work/inferred.yaml" <<'YAML'
platform: kubernetes
YAML
bash scripts/setup.sh --config "$work/inferred.yaml" --output "$work/inferred" > /dev/null
expected_repo=$(git remote get-url origin)
expected_revision=$(git symbolic-ref --short HEAD)
jq -e --arg repo "$expected_repo" --arg rev "$expected_revision" '.repo_url == $repo and .revision == $rev' "$work/inferred/settings.json" >/dev/null
# Rollouts opt-in creates the missing Operator instance, then waits for readiness.
: > "$SETUP_TEST_LOG"
SETUP_TEST_MANIFEST="$work/rollout-manager.json" bash scripts/setup.sh --platform openshift --with-rollouts --output "$work/openshift" > /dev/null
jq -e '.kind == "RolloutManager" and .metadata.namespace == "openshift-gitops" and .spec.namespaceScoped == false' "$work/rollout-manager.json" >/dev/null
grep -q '^wait rolloutmanager/argo-rollouts -n openshift-gitops .*Available' "$SETUP_TEST_LOG"
grep -q '^rollout status deployment/argo-rollouts -n openshift-gitops' "$SETUP_TEST_LOG"
[[ $(grep -n '^apply -f -$' "$SETUP_TEST_LOG" | tail -1 | cut -d: -f1) -lt $(grep -n '^wait rolloutmanager/' "$SETUP_TEST_LOG" | cut -d: -f1) ]]
: > "$SETUP_TEST_LOG"
SETUP_TEST_MANAGERS='{"items":[{"metadata":{"name":"existing","namespace":"shared-rollouts"},"spec":{"namespaceScoped":false}}]}' bash scripts/install-addons.sh openshift "$work/openshift" false false true > /dev/null
grep -q '^wait rolloutmanager/existing -n shared-rollouts' "$SETUP_TEST_LOG"
if grep -q '^apply ' "$SETUP_TEST_LOG"; then exit 1; fi
: > "$SETUP_TEST_LOG"
if SETUP_TEST_MANAGERS='{"items":[{"spec":{"namespaceScoped":true}}]}' bash scripts/install-addons.sh openshift "$work/openshift" false false true > /dev/null 2>&1; then exit 1; fi
if grep -q '^apply ' "$SETUP_TEST_LOG"; then exit 1; fi
# Kubernetes installs a pinned controller, reuses existing controllers, and rejects orphan APIs.
: > "$SETUP_TEST_LOG"
bash scripts/setup.sh --platform kubernetes --with-rollouts --output "$work/kubernetes" > /dev/null
grep -q '^apply --server-side -n argo-rollouts -f .*v1.10.2/install.yaml' "$SETUP_TEST_LOG"
grep -q '^rollout status deployment/argo-rollouts -n argo-rollouts' "$SETUP_TEST_LOG"
: > "$SETUP_TEST_LOG"
SETUP_TEST_ROLLOUT_CONTROLLERS='{"items":[{"metadata":{"name":"argo-rollouts","namespace":"shared-rollouts"},"spec":{"template":{"spec":{"containers":[{"args":[]}]}}}}]}' bash scripts/install-addons.sh kubernetes "$work/kubernetes" false false true > /dev/null
grep -q '^rollout status deployment/argo-rollouts -n shared-rollouts' "$SETUP_TEST_LOG"
if grep -q '^apply ' "$SETUP_TEST_LOG"; then exit 1; fi
: > "$SETUP_TEST_LOG"
if SETUP_TEST_ROLLOUT_APIS=1 bash scripts/install-addons.sh kubernetes "$work/kubernetes" false false true > /dev/null 2>&1; then exit 1; fi
if grep -q '^apply ' "$SETUP_TEST_LOG"; then exit 1; fi
: > "$SETUP_TEST_LOG"
if SETUP_TEST_ROLLOUT_FAIL=1 bash scripts/install-addons.sh openshift "$work/openshift" false false true > /dev/null 2>&1; then exit 1; fi
echo 'Setup checks passed (mock cluster).'
