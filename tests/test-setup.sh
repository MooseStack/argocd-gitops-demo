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
if [[ " $* " == *' -f - '* ]]; then cat >/dev/null; fi
if [[ "$1 $2" == 'auth can-i' && "${SETUP_TEST_AUTH:-yes}" == no ]]; then exit 1; fi
case "$1 $2" in
  'get subscriptions.operators.coreos.com')
    if [[ "${SETUP_TEST_EXISTING:-0}" == 1 ]]; then
      echo '{"items":[{"metadata":{"name":"existing-gitops","namespace":"custom-operators"},"spec":{"name":"openshift-gitops-operator"}}]}'
    else echo '{"items":[]}'; fi;;
  'get packagemanifest') echo gitops-1.22;;
  'get subscription') echo openshift-gitops-operator.v1.22.5;;
  'get argocd')
    if [[ "$3" == -n ]]; then echo '{"items":[{"metadata":{"name":"openshift-gitops"}}]}';
    else echo '{"apiVersion":"argoproj.io/v1beta1","kind":"ArgoCD","metadata":{"name":"openshift-gitops","namespace":"openshift-gitops","uid":"setup-test"},"spec":{}}'; fi;;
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
grep -q '^apply --dry-run=server -f install/openshift/subscription.yaml$' "$SETUP_TEST_LOG"
grep -q '^wait csv/openshift-gitops-operator.v1.22.5 -n openshift-operators' "$SETUP_TEST_LOG"
grep -q '^patch argocd openshift-gitops ' "$SETUP_TEST_LOG"
grep -q 'https://argocd.example.test' "$work/openshift.log"
[[ $(grep -n '^wait csv/' "$SETUP_TEST_LOG" | cut -d: -f1) -lt $(grep -n '^patch argocd ' "$SETUP_TEST_LOG" | cut -d: -f1) ]]
: > "$SETUP_TEST_LOG"
SETUP_TEST_EXISTING=1 bash scripts/setup.sh --platform openshift --output "$work/openshift" > /dev/null
if grep -q 'apply .*subscription.yaml' "$SETUP_TEST_LOG"; then exit 1; fi
grep -q '^wait subscription/existing-gitops -n custom-operators' "$SETUP_TEST_LOG"
: > "$SETUP_TEST_LOG"
bash scripts/setup.sh --platform kubernetes --output "$work/kubernetes" > "$work/kubernetes.log"
grep -q 'download .*v3.5.0/manifests/install-with-hydrator.yaml' "$SETUP_TEST_LOG"
grep -q '^apply --server-side -n argocd -f -$' "$SETUP_TEST_LOG"
grep -q 'port-forward -n argocd' "$work/kubernetes.log"
if grep -q 'subscription\|packagemanifest\|^get argocd\|^get route' "$SETUP_TEST_LOG"; then exit 1; fi
: > "$SETUP_TEST_LOG"
if SETUP_TEST_AUTH=no bash scripts/setup.sh --platform openshift --output "$work/openshift" > /dev/null; then exit 1; fi
if grep -q '^apply\|^patch\|^create' "$SETUP_TEST_LOG"; then exit 1; fi
echo 'Setup checks passed (mock cluster).'
