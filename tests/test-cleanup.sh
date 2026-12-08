#!/usr/bin/env bash
# Verify cleanup boundaries and failure behavior without a cluster.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/rendered/.cleanup"
cat > "$work/rendered/settings.json" <<'JSON'
{"platform":"openshift","namespace":"openshift-gitops","instance":"openshift-gitops"}
JSON
cat > "$work/rendered/.cleanup/argocd-before.json" <<'JSON'
{"metadata":{"name":"openshift-gitops","namespace":"openshift-gitops","uid":"test-instance"},"spec":{"sso":{"provider":"dex"}}}
JSON
cat > "$work/cli" <<'BASH'
#!/usr/bin/env bash
set -eu
printf '%s\n' "$*" >> "$CLEANUP_TEST_LOG"
case "$1 $2" in
  'config current-context') echo test-cluster;;
  'get namespace')
    if [[ "${CLEANUP_TEST_UNLABELED:-0}" == 1 ]]; then echo '{"metadata":{"labels":{}}}';
    else echo '{"metadata":{"labels":{"demo.gitops/part-of":"argocd-gitops-demo"}}}'; fi;;
  'get argocd') printf '{"metadata":{"uid":"%s","resourceVersion":"123"}}\n' "${CLEANUP_TEST_UID:-test-instance}";;
  'api-resources -o')
    if [[ "${CLEANUP_TEST_NO_APIS:-0}" == 0 ]]; then
      printf '%s\n' applications.argoproj.io applicationsets.argoproj.io appprojects.argoproj.io imageupdaters.argocd-image-updater.argoproj.io promotionstrategies.promoter.argoproj.io
    fi;;
  'delete applicationsets.argoproj.io') [[ "${CLEANUP_TEST_FAIL:-0}" == 0 ]];;
  'get cm')
    printf '{"metadata":{"name":"%s","namespace":"argocd","uid":"%s","resourceVersion":"123"},"data":{"application.namespaces":"demo-team,existing-team","applicationsetcontroller.enable.progressive.syncs":"true","notificationscontroller.selfservice.enabled":"false","unrelated":"changed-after-setup"}}\n' "$3" "${CLEANUP_TEST_CM_UID:-cmd-uid}";;
  'get statefulset') echo statefulset.apps/argocd-application-controller;;
  'patch cm')
    while (($#)); do
      if [[ "$1" == --patch-file ]]; then cp "$2" "$CLEANUP_TEST_CM_PATCH"; break; fi
      shift
    done;;
  'patch argocd')
    while (($#)); do
      if [[ "$1" == --patch-file ]]; then cp "$2" "$CLEANUP_TEST_PATCH"; break; fi
      shift
    done;;
esac
BASH
chmod +x "$work/cli"
export KUBECTL="$work/cli" CLEANUP_TEST_LOG="$work/commands" CLEANUP_TEST_PATCH="$work/restore.json"
bash scripts/cleanup.sh --output "$work/rendered" > "$work/preview"
grep -q PREVIEW "$work/preview"
if grep -q '^delete\|^patch' "$CLEANUP_TEST_LOG"; then exit 1; fi
: > "$CLEANUP_TEST_LOG"
bash scripts/cleanup.sh --yes --output "$work/rendered" > /dev/null
grep -q '^delete namespace demo-team demo-dev demo-stage demo-prod demo-isolation demo-verified demo-tracking demo-notifications demo-image-updater demo-helm demo-hydrated-dev demo-hydrated-stage demo-hydrated-prod demo-rollout-canary demo-rollout-bluegreen demo-rollouts demo-console ' "$CLEANUP_TEST_LOG"
# Stop the relocated Application before deleting its namespace and workloads.
[[ $(grep -n '^delete applications.argoproj.io -n demo-notifications ' "$CLEANUP_TEST_LOG" | cut -d: -f1) -lt $(grep -n '^delete namespace ' "$CLEANUP_TEST_LOG" | cut -d: -f1) ]]
jq -e '.[0].op == "test" and .[0].path == "/metadata/uid" and .[2].value.sso.provider == "dex"' "$CLEANUP_TEST_PATCH" >/dev/null
[[ $(grep -n '^delete applicationsets' "$CLEANUP_TEST_LOG" | cut -d: -f1) -lt $(grep -n '^patch argocd' "$CLEANUP_TEST_LOG" | cut -d: -f1) ]]
if grep -q '^delete argocd\|^delete subscription\|^delete crd' "$CLEANUP_TEST_LOG"; then exit 1; fi
for mode in UNLABELED UID FAIL; do
  : > "$CLEANUP_TEST_LOG"
  value=1; [[ "$mode" != UID ]] || value=different-instance
  if env "CLEANUP_TEST_$mode=$value" bash scripts/cleanup.sh --yes --output "$work/rendered" > /dev/null 2>&1; then exit 1; fi
  if grep -q '^delete namespace\|^patch argocd' "$CLEANUP_TEST_LOG"; then exit 1; fi
done
: > "$CLEANUP_TEST_LOG"
CLEANUP_TEST_NO_APIS=1 bash scripts/cleanup.sh --yes --output "$work/rendered" > /dev/null
if grep -q '^delete applications\|^delete promotion\|^delete imageupdater' "$CLEANUP_TEST_LOG"; then exit 1; fi
: > "$CLEANUP_TEST_LOG"
if bash scripts/cleanup.sh --yes --local --output "$work/rendered" > /dev/null 2>&1; then exit 1; fi
if grep -q '^delete\|^patch' "$CLEANUP_TEST_LOG"; then exit 1; fi
jq '.platform="kubernetes" | .namespace="argocd"' "$work/rendered/settings.json" > "$work/settings.json"
mv "$work/settings.json" "$work/rendered/settings.json"
: > "$CLEANUP_TEST_LOG"
bash scripts/cleanup.sh --yes --output "$work/rendered" > /dev/null
if grep -q '^patch argocd' "$CLEANUP_TEST_LOG"; then exit 1; fi
# Reused upstream settings restore only demo edits, preserving later user edits.
cat > "$work/rendered/.cleanup/argocd-cmd-params-cm-before.json" <<'JSON'
{"metadata":{"name":"argocd-cmd-params-cm","namespace":"argocd","uid":"cmd-uid"},"data":{"application.namespaces":"existing-team"}}
JSON
cat > "$work/rendered/.cleanup/argocd-cmd-params-cm-applied.json" <<'JSON'
{"data":{"application.namespaces":"demo-team,existing-team","applicationsetcontroller.enable.progressive.syncs":"true","notificationscontroller.selfservice.enabled":"true"}}
JSON
export CLEANUP_TEST_CM_PATCH="$work/restore-cm.json"
: > "$CLEANUP_TEST_LOG"
bash scripts/cleanup.sh --yes --output "$work/rendered" > /dev/null
jq -e 'any(.[]; .op == "add" and .path == "/data/application.namespaces" and .value == "existing-team") and
  any(.[]; .op == "remove" and .path == "/data/applicationsetcontroller.enable.progressive.syncs") and
  all(.[]; .path != "/data/unrelated" and .path != "/data/notificationscontroller.selfservice.enabled")' "$CLEANUP_TEST_CM_PATCH" >/dev/null
: > "$CLEANUP_TEST_LOG"
if CLEANUP_TEST_CM_UID=other-instance bash scripts/cleanup.sh --yes --output "$work/rendered" > /dev/null 2>&1; then exit 1; fi
if grep -q '^delete\|^patch' "$CLEANUP_TEST_LOG"; then exit 1; fi
echo 'Cleanup checks passed (mock cluster).'
