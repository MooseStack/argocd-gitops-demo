#!/usr/bin/env bash
set -euo pipefail
platform="${1:-openshift}"
output="${2:-rendered}"
[[ "$platform" == openshift || "$platform" == kubernetes ]] || {
  echo "Usage: $0 kubernetes|openshift [rendered-directory]" >&2
  exit 1
}
with_notifications=false with_image_updater=false with_promoter=false with_rollouts=false enable_impersonation=false
enable_console_plugin=false
if (($# >= 2)); then shift 2; elif (($#)); then shift; fi
while (($#)); do
  case "$1" in
    --with-notifications) with_notifications=true;;
    --with-image-updater) with_image_updater=true;;
    --with-promoter) with_promoter=true;;
    --with-rollouts) with_rollouts=true;;
    --enable-impersonation) enable_impersonation=true;;
    --enable-openshift-console-plugin) enable_console_plugin=true;;
    *) echo "Unknown installation option: $1" >&2; exit 1;;
  esac
  shift
done
if $enable_console_plugin && [[ "$platform" != openshift ]]; then
  echo '--enable-openshift-console-plugin requires the openshift platform.' >&2
  exit 1
fi
cli="${KUBECTL:-}"
if [[ -z "$cli" ]]; then
  if [[ "$platform" == openshift ]]; then cli=oc; else cli=kubectl; fi
fi
command -v "$cli" >/dev/null
ns="$(jq -er .namespace "$output/settings.json")"
configured="$(jq -er .platform "$output/settings.json")"
if [[ "$platform" != "$configured" ]]; then
  echo "Rendered platform is $configured; re-render for $platform first." >&2
  exit 1
fi
"$cli" config current-context
# Never claim unrelated namespaces or the shared project named demo.
for namespace in demo-team demo-dev demo-stage demo-prod demo-isolation demo-verified demo-tracking demo-notifications demo-image-updater demo-helm demo-hydrated-dev demo-hydrated-stage demo-hydrated-prod demo-rollout-canary demo-rollout-bluegreen; do
  existing=$("$cli" get namespace "$namespace" --ignore-not-found -o json)
  if [[ -n "$existing" ]] && ! jq -e '.metadata.labels["demo.gitops/part-of"] == "argocd-gitops-demo"' <<< "$existing" >/dev/null; then
    echo "Namespace $namespace already exists without the demo label. Choose unused demo namespace names before proceeding." >&2
    exit 1
  fi
done
# An absent CRD on a new cluster is handled after installation; other API errors propagate.
resources=$("$cli" api-resources -o name)
if [[ $'\n'"$resources"$'\n' == *$'\napplications.argoproj.io\n'* ]]; then
  project=$("$cli" get appproject demo -n "$ns" --ignore-not-found -o json)
  if [[ -n "$project" ]] && ! jq -e '.metadata.labels["demo.gitops/part-of"] == "argocd-gitops-demo"' <<< "$project" >/dev/null; then
    echo 'AppProject demo already exists without the demo label. Refusing to overwrite it.' >&2
    exit 1
  fi
fi
prepare_source_namespaces() {
  # Controllers reconcile these namespaces during installation, before lab prereqs.
  # Reuse the rendered labels so ownership checks and cleanup remain consistent.
  bash scripts/yaml.sh json < "$output/core.yaml" |
    jq '{apiVersion:"v1",kind:"List",items:[.[] | select(.kind == "Namespace") |
      select(.metadata.name == "demo-team" or .metadata.name == "demo-notifications" or .metadata.name == "demo-image-updater")]}' |
    "$cli" apply -f -
}
if [[ "$platform" == kubernetes ]]; then
  "$cli" create namespace "$ns" --dry-run=client -o yaml | "$cli" apply -f -
  server=$("$cli" get deployment argocd-server -n "$ns" --ignore-not-found -o json)
  reuse=false
  if [[ -n "$server" ]]; then
    reuse=true
    if jq -e 'any(.metadata.ownerReferences[]?; .kind == "ArgoCD")' <<< "$server" >/dev/null; then
      echo 'This installation is Operator-managed. Use platform: openshift and the instance name; do not apply upstream settings over it.' >&2
      exit 1
    fi
    echo "Reusing Argo CD in $ns; installation manifests and CRDs will not be reapplied."
    "$cli" explain appproject.spec.sourceIntegrity >/dev/null
  else
    # A different component naming scheme is not an absent installation.
    servers=$("$cli" get deployments -n "$ns" -l app.kubernetes.io/name=argocd-server -o json)
    if jq -e '.items | length > 0' <<< "$servers" >/dev/null; then
      echo 'Existing Argo CD uses custom component names. Use a separate Argo CD namespace or adapt the component names before setup.' >&2
      exit 1
    fi
    servers=$("$cli" get deployments -A -l app.kubernetes.io/name=argocd-server -o json)
    if jq -e '.items | length > 0' <<< "$servers" >/dev/null; then
      echo 'Another upstream instance already exists. Reuse its namespace; a second raw-manifest installation would overwrite shared cluster bindings.' >&2
      exit 1
    fi
    if [[ $'\n'"$resources"$'\n' == *$'\napplications.argoproj.io\n'* ]]; then
      echo 'Argo CD APIs already exist but no supported server was selected. Set the existing namespace/platform or inspect the installation before applying upstream manifests.' >&2
      exit 1
    fi
    version="${ARGOCD_VERSION:-v3.5.0}"
    curl -fsSL "https://raw.githubusercontent.com/argoproj/argo-cd/$version/manifests/install-with-hydrator.yaml" |
      bash scripts/namespace-install.sh "$ns" |
      "$cli" apply --server-side -n "$ns" -f -
  fi
  "$cli" wait --for=condition=Established crd/applications.argoproj.io crd/appprojects.argoproj.io crd/applicationsets.argoproj.io --timeout=180s
  prepare_source_namespaces
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  mkdir -p "$output/.cleanup"
  for name in argocd-cm argocd-cmd-params-cm; do
    "$cli" get cm "$name" -n "$ns" -o json > "$work/$name.json"
    if [[ "$name" == argocd-cm && "$reuse" == true ]]; then
      jq -e '(.data["application.resourceTrackingMethod"] // "annotation") | . == "annotation" or . == "annotation+label"' "$work/$name.json" >/dev/null || {
        echo 'This instance uses label tracking. Configure annotation tracking deliberately or choose a separate Argo CD namespace; setup will not switch existing apps automatically.' >&2
        exit 1
      }
    fi
    if [[ ! -f "$output/.cleanup/$name-before.json" ]]; then
      jq -e 'select(.metadata.uid != null) | {metadata:{name:.metadata.name,namespace:.metadata.namespace,uid:.metadata.uid},data:(.data // {})}' "$work/$name.json" > "$work/before.json"
      cp "$work/before.json" "$output/.cleanup/$name-before.json"
    else
      jq -e --slurpfile current "$work/$name.json" '.metadata.uid == $current[0].metadata.uid' "$output/.cleanup/$name-before.json" >/dev/null || {
        echo 'Saved settings belong to another installation. Use a separate --output directory.' >&2; exit 1;
      }
    fi
    bash scripts/yaml.sh json < "$output/install/$name.yaml" | jq '.[0]' > "$work/desired.json"
    jq -s --arg platform kubernetes --arg name "$name" --argjson reuse "$reuse" --argjson enable_impersonation "$enable_impersonation" -f scripts/merge-install.jq \
      "$work/$name.json" "$work/desired.json" > "$work/patch.json"
    # Preserve the set of values changed across repeated setup runs for cleanup.
    if [[ -f "$output/.cleanup/$name-applied.json" ]]; then
      jq -s '.[0] * .[1]' "$output/.cleanup/$name-applied.json" "$work/patch.json" > "$work/combined.json"
    else cp "$work/patch.json" "$work/combined.json"; fi
    cp "$work/combined.json" "$output/.cleanup/$name-applied.json"
    "$cli" patch cm "$name" -n "$ns" --type merge --patch-file "$work/patch.json"
  done
  controller=$("$cli" get statefulset argocd-application-controller -n "$ns" --ignore-not-found -o name)
  if [[ -z "$controller" ]]; then controller=deployment/argocd-application-controller; fi
  "$cli" rollout restart -n "$ns" deployment/argocd-server deployment/argocd-applicationset-controller deployment/argocd-notifications-controller "$controller"
  "$cli" rollout status -n "$ns" deployment/argocd-server --timeout=300s
  "$cli" rollout status -n "$ns" "$controller" --timeout=300s
  for component in argocd-applicationset-controller argocd-notifications-controller argocd-repo-server; do
    "$cli" rollout status -n "$ns" "deployment/$component" --timeout=300s
  done
elif [[ "$platform" == openshift ]]; then
  # OpenShift GitOps 1.22 must be installed by OLM first. Fail before CR fields can be pruned.
  for field in sourceHydrator imageUpdater applicationSet.sourceNamespaces notifications.sourceNamespaces; do
    "$cli" explain "argocd.spec.$field" --api-version=argoproj.io/v1beta1 >/dev/null
  done
  instance="$(jq -er .instance "$output/settings.json")"
  if ! "$cli" get argocd -n "$ns" -o json | jq -e --arg instance "$instance" 'all(.items[]; .metadata.name == $instance)' >/dev/null; then
    echo "Use a dedicated namespace: another Argo CD instance exists in $ns (shared ConfigMaps would conflict)." >&2
    exit 1
  fi
  current_user=$("$cli" whoami)
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  if "$cli" get argocd "$instance" -n "$ns" >/dev/null 2>&1; then
    "$cli" get argocd "$instance" -n "$ns" -o json > "$work/before.json"
    mkdir -p "$output/.cleanup"
    baseline="$output/.cleanup/argocd-before.json"
    if [[ ! -f "$baseline" ]] || ! jq -e --slurpfile before "$baseline" '
      .metadata as $current | $before[0].metadata |
      .name == $current.name and .namespace == $current.namespace and .uid == $current.uid' "$work/before.json" >/dev/null; then
      jq -e '{apiVersion,kind,metadata:{name:.metadata.name,namespace:.metadata.namespace,uid:.metadata.uid},spec} | select(.spec != null and .metadata.uid != null)' \
        "$work/before.json" > "$baseline.tmp"
      if [[ -f "$baseline" ]]; then
        echo 'Replacing saved settings from another Argo CD instance with the current instance settings.'
        # This marker belongs to the previous instance/cluster, too.
        rm -f -- "$output/.cleanup/console-plugin-added"
      fi
      mv "$baseline.tmp" "$baseline"
    fi
    # Patch only demo settings; preserve default-instance OAuth and resource limits.
    bash scripts/yaml.sh json < "$output/install/argocd.yaml" | jq '.[0]' > "$work/desired.json"
    jq -e '.spec.resourceTrackingMethod == null or .spec.resourceTrackingMethod == "annotation" or .spec.resourceTrackingMethod == "annotation+label"' "$work/before.json" >/dev/null || {
      echo "Existing instance uses label tracking; select an annotation-tracking instance or configure tracking deliberately." >&2; exit 1;
    }
    jq -s --arg platform openshift --arg name "$instance" --argjson reuse true --argjson enable_impersonation "$enable_impersonation" -f scripts/merge-install.jq \
      "$work/before.json" "$work/desired.json" |
      jq --arg user "$current_user" -f scripts/grant-argocd-admin.jq > "$work/argocd-patch.json"
    prepare_source_namespaces
    "$cli" patch argocd "$instance" -n "$ns" --type merge --patch-file "$work/argocd-patch.json"
  elif [[ "$instance" == openshift-gitops && "$ns" == openshift-gitops ]]; then
    echo "Wait for the GitOps Operator to create its default openshift-gitops instance, then rerun installation." >&2
    exit 1
  else
    bash scripts/yaml.sh json < "$output/install/argocd.yaml" | jq '.[0]' |
      jq --arg user "$current_user" -f scripts/grant-argocd-admin.jq > "$work/argocd.json"
    "$cli" create namespace "$ns" --dry-run=client -o yaml | "$cli" apply -f -
    prepare_source_namespaces
    "$cli" apply -f "$work/argocd.json"
  fi
  echo "Granted Argo CD admin access to OpenShift user $current_user."
  echo "The Operator is reconciling the selected instance."
else
  echo "Usage: $0 kubernetes|openshift [rendered-directory]" >&2
  exit 1
fi
if [[ "$platform" == openshift ]]; then
  "$cli" wait -n "$ns" "argocd/$instance" --for=jsonpath='{.status.phase}'=Available --timeout=300s
  if $enable_console_plugin; then
    "$cli" wait --for=create consoleplugin.console.openshift.io/gitops-plugin --timeout=180s
    "$cli" get console.operator.openshift.io cluster -o json > "$work/console.json"
    if ! jq -e '(.spec.plugins // []) | index("gitops-plugin") != null' "$work/console.json" >/dev/null; then
      # Resource version prevents overwriting plugins added by another client.
      jq '{metadata:{resourceVersion:.metadata.resourceVersion},spec:{plugins:((.spec.plugins // []) + ["gitops-plugin"])}}' \
        "$work/console.json" > "$work/console-patch.json"
      mkdir -p "$output/.cleanup"
      "$cli" patch console.operator.openshift.io cluster --type merge --patch-file "$work/console-patch.json"
      touch "$output/.cleanup/console-plugin-added"
    fi
    echo 'GitOps console plugin enabled. Refresh the OpenShift console to load it.'
  fi
  if $with_notifications; then
    # The base ArgoCD patch enables Notifications, including on reused instances.
    "$cli" wait --for=create "deployment/$instance-notifications-controller" -n "$ns" --timeout=300s
    "$cli" rollout status "deployment/$instance-notifications-controller" -n "$ns" --timeout=300s
  fi
fi
if $with_image_updater || $with_promoter || $with_rollouts; then
  bash scripts/install-addons.sh "$platform" "$output" "$with_image_updater" "$with_promoter" "$with_rollouts"
fi
echo "Argo CD setup complete. Run bash scripts/demo.sh run prereqs --output $output before the labs."
