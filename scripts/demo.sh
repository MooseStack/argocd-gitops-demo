#!/usr/bin/env bash
# Shortcuts for presenting already-rendered labs. No implicit installation.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
usage() {
  echo 'Usage: bash scripts/demo.sh list|explain LAB|run LAB|observe LAB|check LAB|apply LAB|basic|all|status|page [--output DIR]'
  echo 'Start here: run prereqs; then basic or run LAB. page prints the dev URL and an HTTP test command.'
  echo 'prereqs creates shared namespaces, project, and permissions. basic runs applicationsets, tracking, notifications, and helm.'
  echo 'run LAB deploys only that lab; observe LAB reads its evidence.'
  echo 'all adds image-updater + impersonation to basic; requires Image Updater. Skips integrity/hydrator/promoter.'
  echo 'Run setup.sh before deploying labs.'
}
explain() {
  case "$1" in
    core) echo 'Lab prereqs: creates shared namespaces, the AppProject, service accounts, and permissions. Run once before the feature labs.';;
    applicationsets) echo 'Creates dev/stage/prod apps from one template. RollingSync updates dev, then stage, then prod once healthy. Expect three Healthy/Synced apps.';;
    tracking) echo 'Identifies owned resources with an exact tracking annotation. Expect demo-tracking-page to have a tracking ID. Copy experiment: docs/3-walkthrough.md, step 2.';;
    notifications) echo 'Sends webhooks to the local sink and https://ntfy.sh/argocd-gitops-demo after a tenant app syncs. Expect an HTTP POST log and an ntfy message with the app name, Succeeded, and revision. The sink may need a second sync after startup.';;
    image-updater) echo 'Polls latest in the registry and pins its digest in the Application. Requires Image Updater + registry access. Push a rebuilt latest image; expect a new sha256 override and pod rollout.';;
    helm) echo 'Loads values-dev.yaml using the values-d*.yaml glob. Expect dev and the merged chart message in the page ConfigMap.';;
    impersonation) echo 'Syncs using a restricted Kubernetes account. Expect configmaps: yes and deployments.apps: no. Requires global impersonation enabled. Enable it, sync, and test denial: docs/3-walkthrough.md, step 6.';;
    integrity) echo 'Requires trusted Git signatures. Needs a signing key + signed-commit branch. Expect unsigned HEAD blocked and trusted signed HEAD accepted. Follow docs/3-walkthrough.md, step 7 first.';;
    hydrator) echo 'Renders Helm into environment/*-next Git branches. Needs Git write credentials + commit server + six branches. Expect preview commits; live deployment waits for merge. Follow docs/3-walkthrough.md, step 8 first.';;
    console) echo 'Enables the OpenShift GitOps console plugin while preserving existing plugins. Requires OpenShift GitOps; prepare starter labs separately. Refresh the console after deployment.';;
    rollout-canary) echo 'Deploys the Canary page with approval pauses and HTTP analysis. Requires Rollouts controller/CRDs. Follow docs/3-walkthrough.md, step 10.';;
    rollout-bluegreen) echo 'Deploys the Blue/Green page with preview HTTP analysis and manual traffic promotion. Requires Rollouts controller/CRDs. Follow docs/3-walkthrough.md, step 10.';;
    terminal) echo 'Enables the web terminal and grants pod exec access in demo-tracking. Requires the tracking lab and Argo CD exec, create permission. Open the tracking pod Terminal.';;
    webhook-secrets) echo 'Configures an OpenShift GitOps webhook Secret reference. Requires .demo-secrets/webhook-token. Observation reports key presence without printing credentials.';;
    promoter) echo 'Merges hydrated changes through dev and stage with health gates. Production waits for PR review. Needs Hydrator + GitHub App + Promoter controller. Follow docs/3-walkthrough.md, step 9 first.';;
  esac
}
action=${1:-help}
(($# == 0)) || shift
lab=''
if [[ "$action" == check || "$action" == apply || "$action" == run || "$action" == observe || "$action" == explain ]]; then
  lab=${1:?Choose a lab; use scripts/demo.sh list}
  shift
  # Keep the existing core bundle name internal; accept core for older commands.
  case "$lab" in prereqs|prerequisites) lab=core;; esac
  case "$lab" in
    console|terminal|webhook-secrets) ;;
    *) [[ "$lab" != */* && -f "$root/labs/$lab.yaml" ]] || { echo "Unknown lab: $lab" >&2; exit 1; };;
  esac
fi
output=rendered
while (($#)); do
  case "$1" in
    --output) output=${2:?Missing output directory}; shift 2;;
    *) usage >&2; exit 1;;
  esac
done
case "$action" in
  help|--help|-h) usage; exit 0;;
  list)
    printf '%s\n' console terminal webhook-secrets
    for file in "$root"/labs/*.yaml; do
      name=${file##*/}; name=${name%.yaml}
      if [[ "$name" == core ]]; then echo prereqs; else echo "$name"; fi
    done
    exit 0;;
  explain) explain "$lab"; exit 0;;
  check|apply|run|observe|basic|all|status|page) ;;
  *) usage >&2; exit 1;;
esac
[[ -f "$output/settings.json" ]] || { echo 'Run bash scripts/setup.sh --config demo.local.yaml first (or select --output DIR).' >&2; exit 1; }
platform=$(jq -er '.platform | select(. == "openshift" or . == "kubernetes")' "$output/settings.json")
ns=$(jq -er '.namespace | strings | select(length > 0)' "$output/settings.json")
cli=${KUBECTL:-}
if [[ -z "$cli" ]]; then
  if [[ "$platform" == openshift ]]; then cli=oc; else cli=kubectl; fi
fi
command -v "$cli" >/dev/null || { echo "Missing required command: $cli" >&2; exit 1; }
"$cli" config current-context
case "$lab" in
  console|terminal|webhook-secrets)
    source "$root/scripts/demo-extras.sh"
    exit 0;;
esac
if [[ "$action" == page ]]; then
  urls=''
  if [[ "$platform" == openshift ]]; then
    endpoint=$("$cli" get route demo-dev -n demo-dev --ignore-not-found -o json)
    if [[ -n "$endpoint" ]]; then
      urls=$(jq -r 'select(.spec.host != null and .spec.host != "") |
        (if .spec.tls then "https://" else "http://" end) + .spec.host + (.spec.path // "/")' <<< "$endpoint")
    fi
  fi
  if [[ -z "$urls" ]]; then
    endpoint=$("$cli" get ingress demo-dev -n demo-dev --ignore-not-found -o json)
    if [[ -n "$endpoint" ]]; then
      urls=$(jq -r '.spec as $spec | $spec.rules[]? |
        select(.host != null and .host != "") | .host as $host |
        (if any($spec.tls[]?.hosts[]?; . == $host) then "https://" else "http://" end) as $scheme |
        .http.paths[]? | $scheme + $host + (.path // "/")' <<< "$endpoint")
    fi
  fi
  if [[ -z "$urls" ]]; then
    echo 'No Route/Ingress hostname found for demo-dev in namespace demo-dev.' >&2
    echo 'Wait for sync, or enable route.enabled (OpenShift) or ingress.enabled with ingress.host in the ApplicationSet Helm values; re-render and apply. See apps/README.md.' >&2
    exit 1
  fi
  echo 'Open the cluster URL below. Expect dev and your Git-managed message.'
  echo 'Test HTTP access (requires reachable ingress/router and working DNS):'
  while IFS= read -r url; do
    printf '%s\n' "$url"
    printf 'curl --fail --show-error %q\n' "$url"
  done <<< "$urls"
elif [[ "$action" == observe ]]; then
  explain "$lab"
  echo 'Snapshot only: rerun while reconciliation progresses. Missing resources may still be starting.'
  case "$lab" in
    applicationsets) "$cli" get applicationsets,applications -n demo-team -l demo.gitops/part-of=argocd-gitops-demo;;
    tracking) "$cli" get configmap demo-tracking-page -n demo-tracking -o 'jsonpath={.metadata.annotations.argocd\.argoproj\.io/tracking-id}{"\n"}';;
    notifications)
      echo 'A successful sync also sends a POST to the external service: https://ntfy.sh/argocd-gitops-demo'
      "$cli" logs -n demo-notifications deployment/demo-notification-sink --tail=30;;
    image-updater)
      "$cli" get application image-updater -n demo-image-updater -o 'jsonpath={.spec.source.helm.parameters}{"\n"}'
      "$cli" get deployment image-updater -n demo-image-updater -o 'jsonpath={.spec.template.spec.containers[0].image}{"\n"}';;
    rollout-canary|rollout-bluegreen)
      workload="demo-$lab"
      "$cli" get application "$workload" -n "$ns"
      "$cli" get rollouts -n "$workload"
      if [[ "$platform" == openshift ]]; then
        "$cli" get route "$workload" -n "$workload" --ignore-not-found
      fi
      "$cli" get ingress "$workload" -n "$workload" --ignore-not-found
      "$cli" get services -n "$workload" -o wide
      "$cli" get replicasets,pods -n "$workload" -l "app=$workload" -L version,checkpath
      "$cli" get analysisruns,jobs -n "$workload";;
    helm) "$cli" get configmap demo-helm-page -n demo-helm -o 'jsonpath={.data.index\.html}{"\n"}';;
    impersonation)
      echo 'Permissions for demo-syncer in namespace demo-isolation:'
      permission=$("$cli" auth can-i create configmaps -n demo-isolation --as=system:serviceaccount:demo-isolation:demo-syncer)
      printf '  Create ConfigMaps: %s\n' "$permission"
      # Accept only an explicit "no", not an API/authentication error.
      if permission=$("$cli" auth can-i create deployments.apps -n demo-isolation --as=system:serviceaccount:demo-isolation:demo-syncer); then
        echo 'Unexpected permission: this account can create Deployments.' >&2; exit 1
      else
        result=$?
        [[ "$result" == 1 && "$permission" == no ]] || exit "$result"
        printf '  Create Deployments: %s\n' "$permission"
      fi;;
    integrity) "$cli" get application demo-verified -n "$ns" -o yaml;;
    hydrator) "$cli" get applications -n "$ns" -l demo.gitops/promotion=argocd-gitops-demo;;
    promoter) "$cli" get promotionstrategies,changetransferpolicies,argocdcommitstatuses -n "$ns";;
    core) "$cli" get appprojects -n "$ns" -l demo.gitops/part-of=argocd-gitops-demo;;
  esac
elif [[ "$action" == status ]]; then
  "$cli" get applications,applicationsets -n demo-team -l demo.gitops/part-of=argocd-gitops-demo
  "$cli" get applications -n demo-notifications -l demo.gitops/part-of=argocd-gitops-demo
  "$cli" get applications,appprojects -n "$ns" -l demo.gitops/part-of=argocd-gitops-demo
else
  labs=("$lab")
  if [[ "$action" == run ]]; then
    explain "$lab"
  elif [[ "$action" == basic ]]; then
    labs=(applicationsets tracking notifications helm)
    echo 'Starter bundle: four feature labs: applicationsets, tracking, notifications, helm.'
  elif [[ "$action" == all ]]; then
    labs=(applicationsets tracking notifications image-updater helm impersonation)
    echo 'Applying labs without Git writes. Skipping integrity, hydrator, and promoter.'
  fi
  # Check every input before changing the cluster.
  for lab in "${labs[@]}"; do
    [[ -f "$output/$lab.yaml" ]] || {
      echo "Render $lab first." >&2
      printf 'bash scripts/render.sh --config %q --output %q\n' "$output/settings.json" "$output" >&2
      exit 1
    }
  done
  if [[ " ${labs[*]} " == *' rollout-canary '* || " ${labs[*]} " == *' rollout-bluegreen '* ]]; then
    "$cli" get crd rollouts.argoproj.io analysistemplates.argoproj.io analysisruns.argoproj.io >/dev/null
  fi
  if [[ " ${labs[*]} " == *' impersonation '* && "$action" != check ]]; then
    enabled=$("$cli" get cm argocd-cm -n "$ns" -o 'jsonpath={.data.application\.sync\.impersonation\.enabled}')
    [[ "$enabled" == true ]] || {
      echo 'The impersonation lab requires global sync impersonation. Existing installations keep this setting unchanged; enable it using docs/3-walkthrough.md step 6 before applying this lab, or run basic.' >&2
      exit 1
    }
  fi
  for lab in "${labs[@]}"; do
    display=$lab
    [[ "$display" != core ]] || display="lab prereqs"
    if [[ "$lab" == core && "$action" != check ]]; then
      # Server dry-run does not persist Namespaces for later objects in a bundle.
      # Bootstrap them before admission checks on namespace-scoped prerequisites.
      prereq_work=$(mktemp -d)
      trap 'rm -rf -- "$prereq_work"' EXIT
      bash "$root/scripts/yaml.sh" json < "$output/core.yaml" > "$prereq_work/core.json"
      jq '{apiVersion:"v1",kind:"List",items:map(select(.kind == "Namespace"))}' \
        "$prereq_work/core.json" > "$prereq_work/prereq-namespaces.json"
      jq '{apiVersion:"v1",kind:"List",items:map(select(.kind != "Namespace"))}' \
        "$prereq_work/core.json" > "$prereq_work/prereq-resources.json"
      echo 'Checking prerequisite namespaces'
      "$cli" apply --dry-run=server -f "$prereq_work/prereq-namespaces.json"
      echo 'Applying prerequisite namespaces before checking namespace-scoped resources'
      "$cli" apply -f "$prereq_work/prereq-namespaces.json"
      echo "Checking $display"
      "$cli" apply --dry-run=server -f "$prereq_work/prereq-resources.json"
      echo "Applying $display"
      "$cli" apply -f "$prereq_work/prereq-resources.json"
      explain "$lab"
      continue
    fi
    if [[ "$lab" == core && "$action" == check ]]; then
      echo 'Read-only check: prerequisite namespaces must already exist. Use run prereqs to create them first.'
    fi
    echo "Checking $display"
    "$cli" apply --dry-run=server -f "$output/$lab.yaml"
    if [[ "$action" != check ]]; then
      echo "Applying $display"
      "$cli" apply -f "$output/$lab.yaml"
      explain "$lab"
    fi
  done
  if [[ "$action" != check ]]; then
    [[ "$lab" != core ]] || lab=prereqs
    echo "Applied resources; reconciliation may still be running. Inspect with: bash scripts/demo.sh observe $lab --output $output"
    echo 'No automatic wait or success assertion. Check Application conditions if health does not progress.'
  fi
fi
