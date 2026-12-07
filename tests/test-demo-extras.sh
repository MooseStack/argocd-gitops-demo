#!/usr/bin/env bash
# Optional-lab contracts without a cluster: dry-runs, platform guards, and credentials.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
for platform in openshift kubernetes; do
  bash "$root/scripts/render.sh" --platform "$platform" --namespace custom-argocd --instance custom --output "$work/$platform"
done
cat > "$work/cli" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$EXTRAS_LOG"
if [[ "$*" == *--dry-run=server* && ${FAIL_CHECK:-0} == 1 ]]; then exit 1; fi
if [[ "$1 $2" == 'get console.operator.openshift.io' ]]; then
  printf '{"metadata":{"resourceVersion":"12"},"spec":{"plugins":["existing"%s]}}\n' "${EXISTING_PLUGIN:-}"
elif [[ "$1 $2" == 'patch console.operator.openshift.io' ]]; then
  while (($#)); do
    if [[ "$1" == --patch-file ]]; then
      jq -e '.metadata.resourceVersion == "12" and .spec.plugins == ["existing","gitops-plugin"]' "$2" >/dev/null
      break
    fi
    shift
  done
elif [[ "$1 $2" == 'create secret' ]]; then
  printf '%s\n' '{"apiVersion":"v1","kind":"Secret","metadata":{"name":"demo-github-webhook","namespace":"custom-argocd"},"data":{"token":"dGVzdA=="}}'
elif [[ "$1 $2" == 'get secret' ]]; then
  echo '{"data":{"token":"dGVzdA=="}}'
elif [[ "$1 $2" == 'get secrets' ]]; then
  echo '{"items":[{"metadata":{"name":"shared"},"data":{"webhook.github.secret":"dGVzdA=="}}]}'
fi
MOCK
chmod +x "$work/cli"
export KUBECTL="$work/cli" EXTRAS_LOG="$work/commands"
cd "$work"
mkdir .demo-secrets
printf '%s' 'synthetic-test-token' > .demo-secrets/webhook-token
chmod 600 .demo-secrets/webhook-token
for lab in console rollouts terminal webhook-secrets; do
  : > "$EXTRAS_LOG"
  bash "$root/scripts/demo.sh" explain "$lab" --output missing
  [[ ! -s "$EXTRAS_LOG" ]]
  bash "$root/scripts/demo.sh" run "$lab" --output "$work/openshift"
  # Every server check precedes every write.
  awk '
    /^(apply|patch) / {
      if (/--dry-run=server/) { if (wrote) exit 1; checked=1 }
      else { if (!checked) exit 1; wrote=1 }
    }
    END { if (!wrote) exit 1 }
  ' "$EXTRAS_LOG"
  if [[ "$lab" == console ]]; then [[ -f "$work/openshift/.cleanup/console-plugin-added" ]]; fi
  : > "$EXTRAS_LOG"
  bash "$root/scripts/demo.sh" check "$lab" --output "$work/openshift"
  if grep -E '^(patch|apply) ' "$EXTRAS_LOG" | grep -v -- --dry-run=server; then exit 1; fi
  : > "$EXTRAS_LOG"
  if FAIL_CHECK=1 bash "$root/scripts/demo.sh" run "$lab" --output "$work/openshift"; then exit 1; fi
  if grep -E '^(patch|apply) ' "$EXTRAS_LOG" | grep -v -- --dry-run=server; then exit 1; fi
  : > "$EXTRAS_LOG"
  bash "$root/scripts/demo.sh" observe "$lab" --output "$work/openshift" > "$work/observe.log"
  if grep -Eq '^(apply|patch|create|delete) ' "$EXTRAS_LOG"; then exit 1; fi
  if grep -q 'dGVzdA==\|synthetic-test-token' "$work/observe.log" "$EXTRAS_LOG"; then exit 1; fi
done
: > "$EXTRAS_LOG"
EXISTING_PLUGIN=',"gitops-plugin"' bash "$root/scripts/demo.sh" run console --output "$work/openshift"
if grep -q '^patch ' "$EXTRAS_LOG"; then exit 1; fi
for lab in console webhook-secrets; do
  : > "$EXTRAS_LOG"
  if bash "$root/scripts/demo.sh" run "$lab" --output "$work/kubernetes"; then exit 1; fi
  if grep -Eq '^(apply|patch|create|delete) ' "$EXTRAS_LOG"; then exit 1; fi
done
: > "$EXTRAS_LOG"
bash "$root/scripts/demo.sh" run terminal --output "$work/kubernetes"
grep -q '^patch configmap argocd-cm -n custom-argocd ' "$EXTRAS_LOG"
if grep -q '^patch argocd ' "$EXTRAS_LOG"; then exit 1; fi
# The Rollouts bundle follows the same Application contract on both platforms.
for platform in openshift kubernetes; do
  bash "$root/scripts/yaml.sh" json < "$work/$platform/rollouts.yaml" |
    jq -e 'length == 1 and .[0].kind == "Application" and
      .[0].metadata.name == "demo-rollouts" and .[0].metadata.namespace == "custom-argocd" and
      .[0].spec.source.path == "apps/rollouts" and .[0].spec.source.helm.releaseName == "demo-rollout" and
      .[0].spec.destination.namespace == "demo-rollouts" and
      .[0].spec.syncPolicy.automated.selfHeal == true and
      (.[0].spec.syncPolicy.syncOptions | index("RespectIgnoreDifferences=true")) != null' >/dev/null
  bash "$root/scripts/yaml.sh" json < "$work/$platform/rollouts.yaml" |
    jq '.[0].spec.source.helm.valuesObject // {}' > "$work/exposure-values.json"
  helm template demo-rollout "$root/apps/rollouts" --namespace demo-rollouts -f "$work/exposure-values.json" |
    bash "$root/scripts/yaml.sh" json |
    jq -e --arg platform "$platform" '
      if $platform == "openshift" then
        any(.[]; .kind == "Route" and .metadata.namespace == "demo-rollouts" and
          .spec.to.name == "demo-rollout" and .spec.tls.termination == "edge")
      else all(.[]; .kind != "Route" and .kind != "Ingress") end' >/dev/null
  bash "$root/scripts/yaml.sh" json < "$work/$platform/core.yaml" |
    jq -e 'any(.[]; .kind == "Namespace" and .metadata.name == "demo-rollouts" and
      .metadata.labels["demo.gitops/part-of"] == "argocd-gitops-demo") and
      any(.[]; .kind == "RoleBinding" and .metadata.namespace == "demo-rollouts") and
      any(.[]; .kind == "AppProject" and .metadata.name == "demo" and
        (.spec.namespaceResourceWhitelist | index({group:"argoproj.io",kind:"Rollout"})) != null and
        (.spec.namespaceResourceWhitelist | index({group:"argoproj.io",kind:"AnalysisTemplate"})) != null) and
      any(.[]; .kind == "Role" and .metadata.namespace == "demo-rollouts" and .metadata.name == "demo-deployer" and
        any(.rules[]; (.apiGroups | index("argoproj.io")) != null and
          (.resources | index("rollouts")) != null and (.resources | index("analysistemplates")) != null)) and
      all(.[]; .metadata.namespace != "demo-console" and
        (.kind != "Namespace" or .metadata.name != "demo-console"))' >/dev/null
  bash "$root/scripts/yaml.sh" json < "$work/$platform/install/terminal-rbac.yaml" |
    jq -e 'all(.[]; .metadata.namespace == "demo-tracking") and
      all(.[] | select(.kind == "RoleBinding") | .subjects[]; .namespace == "custom-argocd")' >/dev/null
done
# An explicit Kubernetes host/class produces an Ingress to the shared Service.
helm template demo-rollout "$root/apps/rollouts" --namespace demo-rollouts \
  --set route.enabled=false --set ingress.enabled=true --set ingress.host=rollouts.example.test --set ingress.className=nginx |
  bash "$root/scripts/yaml.sh" json |
  jq -e 'all(.[]; .kind != "Route") and
    any(.[]; .kind == "Ingress" and .spec.ingressClassName == "nginx" and
      .spec.rules[0].host == "rollouts.example.test" and
      .spec.rules[0].http.paths[0].backend.service.name == "demo-rollout" and
      .spec.rules[0].http.paths[0].backend.service.port.name == "http")' >/dev/null
if helm template demo-rollout "$root/apps/rollouts" --set route.enabled=false --set ingress.enabled=true > "$work/missing-host.log" 2>&1; then exit 1; fi
grep -q 'Set ingress.host' "$work/missing-host.log"
# Stale output must report the exact render command and stop before cluster writes.
mkdir "$work/stale output"
cp "$work/openshift/settings.json" "$work/stale output/settings.json"
: > "$EXTRAS_LOG"
if bash "$root/scripts/demo.sh" run rollouts --output "$work/stale output" > "$work/stale.log" 2>&1; then exit 1; fi
printf 'bash scripts/render.sh --config %q --output %q\n' "$work/stale output/settings.json" "$work/stale output" > "$work/render-command"
grep -Fxf "$work/render-command" "$work/stale.log"
if grep -Eq '^(apply|patch|create|delete|get crd) ' "$EXTRAS_LOG"; then exit 1; fi
# Missing credentials must stop before any writes.
mv .demo-secrets/webhook-token .demo-secrets/saved-token
: > "$EXTRAS_LOG"
if bash "$root/scripts/demo.sh" run webhook-secrets --output "$work/openshift"; then exit 1; fi
if grep -Eq '^(apply|patch|create|delete) ' "$EXTRAS_LOG"; then exit 1; fi
echo 'Optional lab contract checks passed.'
