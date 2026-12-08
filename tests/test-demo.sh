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
    all(.[]; if .kind == "RoleBinding" then all(.subjects[]; .name == "demo-deployer" or .namespace == $ns) else true end)' >/dev/null
  if [[ "$platform" == openshift ]]; then
    jq -e '.instance == "openshift-gitops"' "$defaults/settings.json" >/dev/null
    read_yaml "$defaults/install/argocd.yaml" | jq -e '.[0].metadata.namespace == "openshift-gitops" and .[0].metadata.name == "openshift-gitops"' >/dev/null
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
  # Every Application destination exists with scoped controller access, and
  # independent labs cannot accidentally target the same workload namespace.
  jq -e '
    . as $resources |
    [.[] | select(.kind == "Application") | .spec.destination.namespace] as $destinations |
    ($destinations | length) == ($destinations | unique | length) and
    all($destinations[]; . as $ns |
      any($resources[]; .kind == "Namespace" and .metadata.name == $ns) and
      any($resources[]; .kind == "RoleBinding" and .metadata.namespace == $ns)) and
    all(.[] | select(.kind == "Application" and .spec.sourceHydrator != null);
      .spec.destination.namespace | startswith("demo-hydrated-"))' "$work/all.json" >/dev/null
  while IFS= read -r source; do [[ -d "$source" ]]; done < <(jq -r '.[] | select(.kind == "Application") | (.spec.source // .spec.sourceHydrator.drySource).path' "$work/all.json")
  read_yaml "$out/core.yaml" | jq -e --arg platform "$platform" '
    all(.[]; if .kind == "Namespace" then
      if .metadata.name == "demo-team" or $platform == "kubernetes" then
        (.metadata.labels | has("argocd.argoproj.io/managed-by") | not)
      else .metadata.labels["argocd.argoproj.io/managed-by"] == "custom-argocd" end
    elif .kind == "RoleBinding" then all(.subjects[]; .name == "demo-deployer" or .namespace == "custom-argocd") else true end)' >/dev/null
  read_yaml "$out/core.yaml" | jq -e '
    . as $resources |
    [.[] | select(.kind == "AppProject") | .spec.destinationServiceAccounts[]] as $mappings |
    ($mappings | length) == 13 and all($mappings[];
      . as $mapping | any($resources[];
        .kind == "ServiceAccount" and .metadata.name == $mapping.defaultServiceAccount and .metadata.namespace == $mapping.namespace))' >/dev/null
  if [[ "$platform" == openshift ]]; then
    read_yaml "$out/notifications.yaml" | jq -e '
      any(.[]; .kind == "NotificationsConfiguration" and .metadata.name == "default-notifications-configuration" and
        .spec.services["service.webhook.local-sink"] != null and .spec.triggers["trigger.on-demo-sync"] != null) and
      all(.[]; .kind != "ConfigMap" or .metadata.name != "argocd-notifications-cm")' >/dev/null
  else
    read_yaml "$out/notifications.yaml" | jq -e 'any(.[]; .kind == "ConfigMap" and .metadata.name == "argocd-notifications-cm")' >/dev/null
  fi
  # Tenant notification settings must share the Application's namespace.
  read_yaml "$out/notifications.yaml" | jq -e '
    all(.[]; .metadata.namespace == "demo-notifications")' >/dev/null
  read_yaml "$out/core.yaml" | jq -e '
    any(.[]; .kind == "AppProject" and (.spec.sourceNamespaces | index("demo-notifications")) != null) and
    any(.[]; .kind == "RoleBinding" and .metadata.namespace == "demo-notifications" and
      any(.subjects[]; .name | endswith("notifications-controller")))' >/dev/null
  if [[ "$platform" == openshift ]]; then
    read_yaml "$out/install/argocd.yaml" | jq -e '
      .[0].spec | (.sourceNamespaces | index("demo-notifications")) != null and
      .notifications.sourceNamespaces == ["demo-notifications"]' >/dev/null
  else
    read_yaml "$out/install/argocd-cmd-params-cm.yaml" | jq -e '
      .[0].data["application.namespaces"] | split(",") | index("demo-notifications") != null' >/dev/null
  fi
  # Both platforms retain the additional webhook and subscribe to both destinations.
  read_yaml "$out/notifications.yaml" | jq -er '
    .[] | select(.kind == "NotificationsConfiguration" or
      (.kind == "ConfigMap" and .metadata.name == "argocd-notifications-cm")) |
    (.data // (.spec.services + .spec.templates))["service.webhook.ntfy"]' |
    bash scripts/yaml.sh json | jq -e '.[0].url == "https://ntfy.sh"' >/dev/null
  read_yaml "$out/notifications.yaml" | jq -er '
    .[] | select(.kind == "NotificationsConfiguration" or
      (.kind == "ConfigMap" and .metadata.name == "argocd-notifications-cm")) |
    (.data // .spec.templates)["template.demo-sync"]' |
    bash scripts/yaml.sh json | jq -e '
      .[0].webhook | .["local-sink"].path == "/events" and
      .ntfy.method == "POST" and .ntfy.path == "/argocd-gitops-demo" and
      (.ntfy.body | contains("{{.app.metadata.name}}") and contains("{{.app.status.sync.revision}}"))' >/dev/null
  read_yaml "$out/notifications.yaml" | jq -e '
    any(.[]; .kind == "Application" and
      (.metadata.annotations | has("notifications.argoproj.io/subscribe.on-demo-sync.local-sink") and
        has("notifications.argoproj.io/subscribe.on-demo-sync.ntfy")))' >/dev/null
  read_yaml "$out/applicationsets.yaml" | jq -e --arg repo "$repo" '
    .[0] | select(.apiVersion == "argoproj.io/v1alpha1" and .kind == "ApplicationSet") | .spec | (.strategy.rollingSync.steps | length) == 3 and .template.spec.source.path == "apps/argocd-gitops-demo" and
    (.template.spec | has("syncPolicy") | not) and .template.metadata.name == "demo-{{ .env }}" and
    .template.spec.source.helm.valueFiles == ["values-{{ .env }}.yaml"] and
    (.template.spec.source.helm.valuesObject // {} | has("environment") | not) and
    .template.spec.source.repoURL == $repo and .template.spec.source.targetRevision == "feature/demo"' >/dev/null
  if [[ "$platform" == kubernetes ]]; then
    jq -e 'all(.[];
      if .kind == "ApplicationSet" then .spec.template.spec.source.helm.valuesObject.route.enabled == false
      elif .kind == "Application" and .spec.source.path == "apps/argocd-gitops-demo" then .spec.source.helm.valuesObject.route.enabled == false
      elif .kind == "Application" and .spec.sourceHydrator != null then .spec.sourceHydrator.drySource.helm.valuesObject.route.enabled == false
      else true end)' "$work/all.json" >/dev/null
  fi
  read_yaml "$out/impersonation.yaml" | jq -e '
    any(.[]; .kind == "AppProject" and (.spec.namespaceResourceWhitelist | index({group:"apps",kind:"Deployment"})) != null) and
    any(.[]; .kind == "Role" and .metadata.name == "demo-configmap-writer" and .rules[0].resources == ["configmaps"] and (.rules[0].verbs | index("*") | not))' >/dev/null
  read_yaml "$out/promoter.yaml" | jq -e '
    any(.[]; .kind == "ScmProvider" and .spec.github.appID == 123 and .spec.github.installationID == 456) and
    any(.[]; .kind == "PromotionStrategy" and .spec.environments[-1].autoMerge == false and (.spec | has("orderCommitStatusRef") | not))' >/dev/null
  read_yaml "$out/hydrator.yaml" | jq -e '
    all(.[]; .spec.sourceHydrator as $h | $h.hydrateTo.targetBranch == ($h.syncSource.targetBranch + "-next") and $h.syncSource.path != ".")' >/dev/null
  read_yaml "$out/image-updater.yaml" | jq -e '
    all(.[]; .metadata.name == "image-updater" and .metadata.namespace == "demo-image-updater") and
    any(.[]; .kind == "Application" and .spec.source.helm.releaseName == "image-updater" and
      .spec.destination.namespace == "demo-image-updater") and
    any(.[]; .kind == "ImageUpdater" and .metadata.namespace == "demo-image-updater" and .spec.namespace == "demo-image-updater" and
      .spec.applicationRefs[0].namePattern == "image-updater" and .spec.writeBackConfig.method == "argocd")' >/dev/null
  if [[ "$platform" == openshift ]]; then
    read_yaml "$out/install/argocd.yaml" | jq -e '.[0].metadata.name == "custom" and .[0].metadata.namespace == "custom-argocd"' >/dev/null
    read_yaml "$out/install/argocd.yaml" | jq -e '.[0].spec.imageUpdater.env == [{name:"IMAGE_UPDATER_INTERVAL",value:"1m"},{name:"IMAGE_UPDATER_WATCH_NAMESPACES",value:"openshift-gitops,demo-image-updater"}]' >/dev/null
    read_yaml "$out/core.yaml" | jq -e 'any(.[]; .subjects[0].name == "custom-argocd-application-controller")' >/dev/null
  else
    read_yaml "$out/core.yaml" | jq -e 'any(.[]; .subjects[0].name == "argocd-application-controller")' >/dev/null
  fi
done
# Resolve the ApplicationSet's values path for every generated environment and
# check the resulting page and inherited chart defaults.
shared_replicas=$(read_yaml apps/argocd-gitops-demo/values.yaml | jq -er '.[0].replicaCount')
read_yaml labs/applicationsets.yaml | jq -r '
  .[0].spec | .template.spec.source as $source |
  .generators[].list.elements[] | .env as $env |
  [$env, $source.path, ($source.helm.valueFiles[0] | gsub("{{ \\.env }}"; $env))] | @tsv' |
while IFS=$'\t' read -r env chart values; do
  helm template "demo-$env" "$chart" -f "$chart/$values" |
    bash scripts/yaml.sh json | jq -e --arg env "$env" --argjson replicas "$shared_replicas" '
      any(.[]; .kind == "ConfigMap" and (.data["index.html"] | contains($env) and contains("Welcome to the " + $env + " environment"))) and
      any(.[]; .kind == "Deployment" and .spec.replicas == $replicas)' >/dev/null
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
# Model admission rejecting namespaced objects until namespaces are persisted.
if [[ "$*" == *"/prereq-namespaces.json" || "$*" == *"/prereq-resources.json" ]]; then
  input=${!#}
  printf '%s\n' "${*:1:$#-1} ${input##*/}" >> "$DEMO_TEST_LOG"
  if [[ "$input" == */prereq-namespaces.json ]]; then
    jq -e '.items | length > 0 and all(.[]; .kind == "Namespace")' "$input" >/dev/null
    if [[ "${DEMO_TEST_FAIL_NAMESPACES:-0}" == 1 ]]; then exit 1; fi
    if [[ "$*" != *--dry-run* ]]; then touch "$DEMO_TEST_LOG.namespaces"; fi
  else
    jq -e '.items | length > 0 and all(.[]; .kind != "Namespace")' "$input" >/dev/null
    [[ -f "$DEMO_TEST_LOG.namespaces" ]] || { echo 'namespace not found' >&2; exit 1; }
    if [[ "${DEMO_TEST_FAIL_PREREQ_RESOURCES:-0}" == 1 ]]; then exit 1; fi
  fi
else
  printf '%s\n' "$*" >> "$DEMO_TEST_LOG"
fi
if [[ "$1 $2" == 'get route' || "$1 $2" == 'get ingress' ]]; then
  if [[ "${DEMO_TEST_ENDPOINT_ERROR:-0}" == 1 ]]; then echo 'API unavailable' >&2; exit 1; fi
  if [[ "$2" == route ]]; then printf '%s\n' "${DEMO_TEST_ROUTE:-}";
  else printf '%s\n' "${DEMO_TEST_INGRESS:-}"; fi
fi
if [[ "$1 $2 $3" == 'get cm argocd-cm' ]]; then
  printf '%s' "${DEMO_TEST_IMPERSONATION:-true}"
fi
if [[ "$*" == *--dry-run=server* && "${DEMO_TEST_FAIL:-0}" == 1 ]]; then exit 1; fi
if [[ "$*" == 'auth can-i create configmaps '* ]]; then
  echo yes; exit 0
fi
if [[ "$*" == 'auth can-i create deployments.apps '* ]]; then
  if [[ "${DEMO_TEST_RBAC_ERROR:-0}" == 1 ]]; then echo 'API unavailable' >&2; exit 1; fi
  echo no; exit 1
fi
if [[ -n "${DEMO_TEST_FAIL_LAB:-}" && "$*" == *"/$DEMO_TEST_FAIL_LAB.yaml" ]]; then exit 1; fi
BASH
chmod +x "$work/cluster-cli"
export KUBECTL="$work/cluster-cli" DEMO_TEST_LOG="$work/commands"
bash scripts/demo.sh list | sort > "$work/labs"
[[ $(wc -l < "$work/labs") == 15 ]]
grep -qx prereqs "$work/labs"
if grep -qx core "$work/labs"; then exit 1; fi
bash scripts/demo.sh explain prereqs --output "$work/not-rendered" | grep -q 'Lab prereqs'
# Explicit prereqs and legacy names apply the same resources once.
bash scripts/demo.sh run prereqs --output "$work/profile" > "$work/prerequisites.log"
cat > "$work/expected-prereqs" <<'COMMANDS'
config current-context
apply --dry-run=server -f prereq-namespaces.json
apply -f prereq-namespaces.json
apply --dry-run=server -f prereq-resources.json
apply -f prereq-resources.json
COMMANDS
cmp "$work/expected-prereqs" "$DEMO_TEST_LOG"
grep -q 'Applying lab prereqs' "$work/prerequisites.log"
cp "$DEMO_TEST_LOG" "$work/prerequisite-commands"
: > "$DEMO_TEST_LOG"
bash scripts/demo.sh run core --output "$work/profile" > /dev/null
cmp "$work/prerequisite-commands" "$DEMO_TEST_LOG"
: > "$DEMO_TEST_LOG"
bash scripts/demo.sh run prerequisites --output "$work/profile" > /dev/null
cmp "$work/prerequisite-commands" "$DEMO_TEST_LOG"
# Failures in either phase stop before dependent resources are applied.
: > "$DEMO_TEST_LOG"
if DEMO_TEST_FAIL_NAMESPACES=1 bash scripts/demo.sh run prereqs --output "$work/profile"; then exit 1; fi
head -n 2 "$work/expected-prereqs" > "$work/expected-prereq-failure"
cmp "$work/expected-prereq-failure" "$DEMO_TEST_LOG"
: > "$DEMO_TEST_LOG"
if DEMO_TEST_FAIL_PREREQ_RESOURCES=1 bash scripts/demo.sh run prereqs --output "$work/profile"; then exit 1; fi
head -n 4 "$work/expected-prereqs" > "$work/expected-prereq-failure"
cmp "$work/expected-prereq-failure" "$DEMO_TEST_LOG"
# check remains read-only and reports why absent namespaces cannot be bootstrapped.
: > "$DEMO_TEST_LOG"
bash scripts/demo.sh check prereqs --output "$work/profile" > "$work/check-prereqs.log"
[[ $(wc -l < "$DEMO_TEST_LOG") == 2 ]]
grep -q '^apply --dry-run=server ' "$DEMO_TEST_LOG"
grep -q 'Read-only check: prerequisite namespaces must already exist' "$work/check-prereqs.log"
# The ApplicationSet lab must only check/apply its own manifest.
: > "$DEMO_TEST_LOG"
bash scripts/demo.sh run applicationsets --output "$work/profile" > /dev/null
{
  echo 'config current-context'
  echo "apply --dry-run=server -f $work/profile/applicationsets.yaml"
  echo "apply -f $work/profile/applicationsets.yaml"
} > "$work/expected-applicationsets"
cmp "$work/expected-applicationsets" "$DEMO_TEST_LOG"
: > "$DEMO_TEST_LOG"
bash scripts/demo.sh apply tracking --output "$work/profile"
[[ $(wc -l < "$DEMO_TEST_LOG") == 3 ]]
sed -n '2p' "$DEMO_TEST_LOG" | grep -q 'apply --dry-run=server'
sed -n '3p' "$DEMO_TEST_LOG" | grep -q '^apply -f'
: > "$DEMO_TEST_LOG"
if DEMO_TEST_FAIL=1 bash scripts/demo.sh apply tracking --output "$work/profile"; then exit 1; fi
[[ $(wc -l < "$DEMO_TEST_LOG") == 2 ]]
if bash scripts/demo.sh apply ../tracking --output "$work/profile"; then exit 1; fi
: > "$DEMO_TEST_LOG"
bash scripts/demo.sh all --output "$work/profile"
{
  echo 'config current-context'
  echo 'get cm argocd-cm -n flag-wins -o jsonpath={.data.application\.sync\.impersonation\.enabled}'
  for lab in applicationsets tracking notifications image-updater helm impersonation; do
    echo "apply --dry-run=server -f $work/profile/$lab.yaml"
    echo "apply -f $work/profile/$lab.yaml"
  done
} > "$work/expected-all"
cmp "$work/expected-all" "$DEMO_TEST_LOG"
# Do not run the RBAC boundary experiment with impersonation disabled.
: > "$DEMO_TEST_LOG"
if DEMO_TEST_IMPERSONATION=false bash scripts/demo.sh run impersonation --output "$work/profile"; then exit 1; fi
if grep -q '^apply ' "$DEMO_TEST_LOG"; then exit 1; fi
# A failure midway through the batch must prevent all later applies.
: > "$DEMO_TEST_LOG"
if DEMO_TEST_FAIL_LAB=tracking bash scripts/demo.sh all --output "$work/profile"; then exit 1; fi
head -n 5 "$work/expected-all" > "$work/expected-failure"
cmp "$work/expected-failure" "$DEMO_TEST_LOG"
# Missing inputs fail before the first apply, even when an earlier lab exists.
mkdir "$work/incomplete"
cp "$work/profile/settings.json" "$work/profile/core.yaml" "$work/incomplete/"
: > "$DEMO_TEST_LOG"
if bash scripts/demo.sh all --output "$work/incomplete"; then exit 1; fi
[[ $(wc -l < "$DEMO_TEST_LOG") == 1 ]]
# Guided commands retain failure handling and keep observations read-only.
: > "$DEMO_TEST_LOG"
bash scripts/demo.sh explain hydrator --output "$work/not-rendered" | grep -q 'Git write credentials'
[[ ! -s "$DEMO_TEST_LOG" ]]
bash scripts/demo.sh run tracking --output "$work/profile"
{
  echo 'config current-context'
  for lab in tracking; do
    echo "apply --dry-run=server -f $work/profile/$lab.yaml"
    echo "apply -f $work/profile/$lab.yaml"
  done
} > "$work/expected-run"
cmp "$work/expected-run" "$DEMO_TEST_LOG"
: > "$DEMO_TEST_LOG"
bash scripts/demo.sh basic --output "$work/profile"
{
  echo 'config current-context'
  for lab in applicationsets tracking notifications helm; do
    echo "apply --dry-run=server -f $work/profile/$lab.yaml"
    echo "apply -f $work/profile/$lab.yaml"
  done
} > "$work/expected-basic"
cmp "$work/expected-basic" "$DEMO_TEST_LOG"
: > "$DEMO_TEST_LOG"
for lab in applicationsets tracking notifications image-updater helm impersonation integrity hydrator promoter core; do
  bash scripts/demo.sh observe "$lab" --output "$work/profile"
done
if grep -Eq '^(apply|patch|delete) ' "$DEMO_TEST_LOG"; then exit 1; fi
grep -Fq 'get configmap demo-tracking-page -n demo-tracking -o jsonpath={.metadata.annotations.argocd\.argoproj\.io/tracking-id}' "$DEMO_TEST_LOG"
grep -Fq 'get application image-updater -n demo-image-updater -o jsonpath={.spec.source.helm.parameters}' "$DEMO_TEST_LOG"
grep -Fq 'get deployment image-updater -n demo-image-updater -o jsonpath={.spec.template.spec.containers[0].image}' "$DEMO_TEST_LOG"
if DEMO_TEST_RBAC_ERROR=1 bash scripts/demo.sh observe impersonation --output "$work/profile"; then exit 1; fi
: > "$DEMO_TEST_LOG"
# Discover actual hosts and protocol without creating resources or forwarding ports.
DEMO_TEST_ROUTE='{"spec":{"host":"dev.apps.example.test","path":"/"}}'   bash scripts/demo.sh page --output "$work/openshift-defaults" > "$work/page.log"
grep -q '^http://dev.apps.example.test/$' "$work/page.log"
grep -q '^curl --fail --show-error http://dev.apps.example.test/$' "$work/page.log"
DEMO_TEST_ROUTE='{"spec":{"host":"secure.apps.example.test","tls":{"termination":"edge"},"path":"/demo"}}'   bash scripts/demo.sh page --output "$work/openshift-defaults" > "$work/page.log"
grep -q '^https://secure.apps.example.test/demo$' "$work/page.log"
export DEMO_TEST_INGRESS='{"spec":{"tls":[{"hosts":["dev.example.test"]}],"rules":[{"host":"dev.example.test","http":{"paths":[{"path":"/"}]}},{"host":"plain.example.test","http":{"paths":[{"path":"/demo"}]}}]}}'
# OpenShift falls back to Ingress when the Route is absent.
bash scripts/demo.sh page --output "$work/openshift-defaults" > "$work/page.log"
grep -q '^https://dev.example.test/$' "$work/page.log"
grep -q '^http://plain.example.test/demo$' "$work/page.log"
: > "$DEMO_TEST_LOG"
bash scripts/demo.sh page --output "$work/profile" > "$work/page.log"
grep -q '^https://dev.example.test/$' "$work/page.log"
if grep -Eq '^(port-forward|apply|patch|create|delete|get route) ' "$DEMO_TEST_LOG"; then exit 1; fi
unset DEMO_TEST_INGRESS
if bash scripts/demo.sh page --output "$work/profile" > "$work/page.log" 2>&1; then exit 1; fi
grep -q 'No Route/Ingress hostname found' "$work/page.log"
if DEMO_TEST_ENDPOINT_ERROR=1 bash scripts/demo.sh page --output "$work/profile" > "$work/page.log" 2>&1; then exit 1; fi
grep -q 'API unavailable' "$work/page.log"
unset KUBECTL DEMO_TEST_LOG
# Reject a second OpenShift instance before applying its CR or core resources.
cat > "$work/conflicting-cli" <<'BASH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DEMO_TEST_LOG"
if [[ "$1 $2" == 'get argocd' ]]; then
  echo '{"items":[{"metadata":{"name":"another-instance"}}]}'
fi
BASH
chmod +x "$work/conflicting-cli"
: > "$work/conflicting-commands"
if KUBECTL="$work/conflicting-cli" DEMO_TEST_LOG="$work/conflicting-commands" bash scripts/install.sh openshift "$work/openshift"; then exit 1; fi
if grep -q 'apply -f .*yaml' "$work/conflicting-commands"; then exit 1; fi
# Existing default instances are patched with spec only, preserving OAuth.
cat > "$work/default-cli" <<'BASH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DEMO_TEST_LOG"
if [[ "$1" == whoami ]]; then
  echo presenter
elif [[ "$1 $2 $3" == 'get argocd -n' ]]; then
  echo '{"items":[{"metadata":{"name":"openshift-gitops"}}]}'
elif [[ "$1 $2" == 'get argocd' ]]; then
  echo '{"apiVersion":"argoproj.io/v1beta1","kind":"ArgoCD","metadata":{"name":"openshift-gitops","namespace":"openshift-gitops","uid":"default-test"},"spec":{"sso":{"provider":"dex"},"sourceNamespaces":["existing-team"],"applicationSet":{"sourceNamespaces":["existing-team"],"extraCommandArgs":["--loglevel=debug"]},"notifications":{"sourceNamespaces":["existing-team"]},"rbac":{"policy":"g, real-admins, role:admin"}}}'
elif [[ "$1 $2" == 'patch argocd' ]]; then
  while (($#)); do
    if [[ "$1" == --patch-file ]]; then cp "$2" "$DEMO_TEST_PATCH"; break; fi
    shift
  done
fi
BASH
chmod +x "$work/default-cli"
KUBECTL="$work/default-cli" DEMO_TEST_LOG="$work/default-commands" DEMO_TEST_PATCH="$work/default-patch.json" \
  bash scripts/install.sh openshift "$work/openshift-defaults"
jq -e 'keys == ["spec"] and .spec.imageUpdater.enabled == true and (.spec | has("sso") | not) and
  .spec.rbac.policy == "g, real-admins, role:admin\ng, presenter, role:admin\n" and
  .spec.rbac.scopes == "[groups, preferred_username]" and (.spec | has("extraConfig") | not) and
  .spec.sourceNamespaces == ["demo-image-updater","demo-notifications","demo-team","existing-team"] and
  .spec.applicationSet.extraCommandArgs == ["--enable-progressive-syncs","--loglevel=debug"]' "$work/default-patch.json" >/dev/null
if grep -q 'apply -f .*install/argocd.yaml' "$work/default-commands"; then exit 1; fi
# RBAC grants preserve custom defaults/scopes and remain stable on repeated setup.
printf '%s\n' '{"spec":{"rbac":{"defaultPolicy":"role:readonly","scopes":"[groups, email]","policy":"g, real-admins, role:admin"}}}' |
  jq --arg user presenter -f scripts/grant-argocd-admin.jq > "$work/rbac.json"
jq -e '.spec.rbac.defaultPolicy == "role:readonly" and .spec.rbac.scopes == "[groups, email, preferred_username]"' "$work/rbac.json" >/dev/null
jq --arg user presenter -f scripts/grant-argocd-admin.jq "$work/rbac.json" > "$work/rbac-again.json"
cmp "$work/rbac.json" "$work/rbac-again.json"
if jq --arg user 'bad,user' -f scripts/grant-argocd-admin.jq "$work/rbac.json" >/dev/null 2>&1; then exit 1; fi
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
helm template contract apps/argocd-gitops-demo -f apps/argocd-gitops-demo/values-dev.yaml |
  bash scripts/yaml.sh json | jq -e '
    any(.[]; .kind == "Deployment" and .spec.template.spec.securityContext.runAsNonRoot == true and (.spec.template.spec.securityContext | has("runAsUser") | not)) and
    any(.[]; .kind == "ConfigMap" and (.data["index.html"] | contains("dev")))' >/dev/null
# Page values are visible and escaped as text rather than HTML markup.
helm template contract apps/argocd-gitops-demo --set-string 'message=<b>hello</b>' --set environment=test-env |
  bash scripts/yaml.sh json | jq -e '
    any(.[]; .kind == "ConfigMap" and
      (.data["index.html"] | contains("&lt;b&gt;hello&lt;/b&gt;") and contains("test-env") and contains("docker.io/moosestack/argocd-gitops-demo:latest")))' >/dev/null
helm lint apps/argocd-gitops-demo
# Every page input must change the pod checksum, including image and environment.
page_checksum() {
  helm template contract apps/argocd-gitops-demo "$@" | bash scripts/yaml.sh json |
    jq -er '.[] | select(.kind == "Deployment") | .spec.template.metadata.annotations["checksum/page"]'
}
checksum=$(page_checksum)
[[ "$checksum" != "$(page_checksum --set environment=stage)" ]]
[[ "$checksum" != "$(page_checksum --set-string image.tag=latest@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)" ]]
echo 'Shell contract checks passed.'
