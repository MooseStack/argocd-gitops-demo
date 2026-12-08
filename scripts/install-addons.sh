#!/usr/bin/env bash
# Optional lab controllers. Called by install.sh after base installation succeeds.
set -euo pipefail
platform=${1:?Missing platform}
output=${2:?Missing render directory}
with_image_updater=${3:-false}
with_promoter=${4:-false}
with_rollouts=${5:-false}
ns=$(jq -er .namespace "$output/settings.json")
instance=$(jq -er .instance "$output/settings.json")
cli=${KUBECTL:-}
if [[ -z "$cli" ]]; then
  if [[ "$platform" == openshift ]]; then cli=oc; else cli=kubectl; fi
fi
if [[ "$platform" == openshift ]]; then
  if $with_image_updater; then
    # Base installation already enables this Operator-managed controller.
    "$cli" wait --for=create "deployment/$instance-argocd-image-updater-controller" -n "$ns" --timeout=300s
    "$cli" rollout status "deployment/$instance-argocd-image-updater-controller" -n "$ns" --timeout=300s
  fi
  if $with_promoter; then
    "$cli" explain argocd.spec.promoter --api-version=argoproj.io/v1beta1 >/dev/null
    "$cli" patch argocd "$instance" -n "$ns" --type merge --patch-file "$output/install/promoter.yaml"
    service="$instance-promoter-apiserver"
    secret="$service-tls"
    "$cli" wait --for=create "service/$service" -n "$ns" --timeout=300s
    "$cli" annotate service "$service" -n "$ns" \
      "service.beta.openshift.io/serving-cert-secret-name=$secret" --overwrite
    "$cli" wait --for=create "secret/$secret" -n "$ns" --timeout=180s
    "$cli" wait "secret/$secret" -n "$ns" --for=jsonpath='{.data.tls\.crt}' --timeout=180s
    "$cli" annotate argocd "$instance" -n "$ns" demo.gitops/reconcile=promoter-tls-ready --overwrite
    "$cli" wait --for=create "deployment/$instance-promoter-controller-manager" -n "$ns" --timeout=300s
    "$cli" rollout status "deployment/$instance-promoter-controller-manager" -n "$ns" --timeout=300s
    "$cli" wait --for=create apiservice/v1alpha1.view.promoter.argoproj.io --timeout=300s
    "$cli" wait apiservice/v1alpha1.view.promoter.argoproj.io --for=condition=Available --timeout=300s
  fi
else
  if $with_image_updater; then
    existing=$("$cli" get deployment argocd-image-updater-controller -n "$ns" --ignore-not-found -o name)
    if [[ -z "$existing" ]]; then
      controllers=$("$cli" get deployments -A -l 'app.kubernetes.io/name in (argocd-image-updater,argocd-image-updater-controller)' -o json)
      if jq -e '.items | length > 0' <<< "$controllers" >/dev/null; then
        echo 'Image Updater already exists with another namespace/name. Configure it for the selected Argo CD instead of installing a duplicate.' >&2; exit 1
      fi
      apis=$("$cli" api-resources -o name)
      if [[ $'\n'"$apis"$'\n' == *$'\nimageupdaters.argocd-image-updater.argoproj.io\n'* ]]; then
        echo 'Image Updater APIs already exist without the selected controller. Inspect the existing installation before installing another.' >&2; exit 1
      fi
      curl -fsSL https://raw.githubusercontent.com/argoproj-labs/argocd-image-updater/v1.1.0/config/install.yaml |
        bash scripts/namespace-install.sh "$ns" | "$cli" apply --server-side -n "$ns" -f -
    else
      echo "Reusing Image Updater in $ns."
    fi
    "$cli" wait --for=condition=Established crd/imageupdaters.argocd-image-updater.argoproj.io --timeout=180s
    "$cli" rollout status deployment/argocd-image-updater-controller -n "$ns" --timeout=300s
  fi
  if $with_promoter; then
    existing=$("$cli" get deployment promoter-controller-manager -n promoter-system --ignore-not-found -o name)
    if [[ -z "$existing" ]]; then
      apis=$("$cli" api-resources -o name)
      if [[ $'\n'"$apis"$'\n' == *$'\npromotionstrategies.promoter.argoproj.io\n'* ]]; then
        echo 'Promoter APIs already exist without the standard controller. Inspect the existing installation before installing another.' >&2; exit 1
      fi
      "$cli" apply --server-side -f https://github.com/argoproj-labs/gitops-promoter/releases/download/v0.35.0/install-without-ui.yaml
    else
      echo 'Reusing GitOps Promoter in promoter-system.'
    fi
    "$cli" wait --for=condition=Established crd/promotionstrategies.promoter.argoproj.io --timeout=180s
    "$cli" rollout status deployment/promoter-controller-manager -n promoter-system --timeout=300s
  fi
fi

if $with_rollouts; then
  if [[ "$platform" == openshift ]]; then
    "$cli" wait --for=condition=Established crd/rolloutmanagers.argoproj.io --timeout=180s
    managers=$("$cli" get rolloutmanagers -A -o json)
    count=$(jq '.items | length' <<< "$managers")
    if ((count > 0)); then
      if ! jq -e '.items | length == 1 and (.[0].spec.namespaceScoped != true) and
        ((.[0].spec.extraCommandArgs // []) | length == 0)' <<< "$managers" >/dev/null; then
        echo 'Existing RolloutManagers have custom scope or arguments. Configure a controller for both rollout lab namespaces instead of installing a duplicate.' >&2; exit 1
      fi
      rollout_ns=$(jq -r '.items[0].metadata.namespace' <<< "$managers")
      manager=$(jq -r '.items[0].metadata.name' <<< "$managers")
      echo "Reusing RolloutManager $rollout_ns/$manager."
    else
      rollout_ns=$ns
      manager=argo-rollouts
      controllers=$("$cli" get deployments -A -l app.kubernetes.io/name=argo-rollouts -o json)
      if jq -e '.items | length > 0' <<< "$controllers" >/dev/null; then
        echo 'A Rollouts controller already exists without a RolloutManager. Inspect it before installing an Operator-managed controller.' >&2; exit 1
      fi
      manifest=$(jq -n --arg ns "$rollout_ns" --arg name "$manager" \
        '{apiVersion:"argoproj.io/v1alpha1",kind:"RolloutManager",metadata:{name:$name,namespace:$ns},spec:{namespaceScoped:false}}')
      printf '%s\n' "$manifest" | "$cli" apply --dry-run=server -f -
      printf '%s\n' "$manifest" | "$cli" apply -f -
    fi
    "$cli" wait "rolloutmanager/$manager" -n "$rollout_ns" --for=jsonpath='{.status.phase}'=Available --timeout=300s
  else
    rollout_ns=argo-rollouts
    controllers=$("$cli" get deployments -A -l app.kubernetes.io/name=argo-rollouts -o json)
    count=$(jq '.items | length' <<< "$controllers")
    if ((count > 0)); then
      if ! jq -e '.items | length == 1 and .[0].metadata.name == "argo-rollouts" and
        ([.[0].spec.template.spec.containers[] | (.args // [])[] |
          select(test("^--(namespaced|instance-id)(=|$)"))] | length == 0)' <<< "$controllers" >/dev/null; then
        echo 'Existing Rollouts controllers have custom names or scope. Configure them for both rollout lab namespaces instead of installing a duplicate.' >&2; exit 1
      fi
      rollout_ns=$(jq -r '.items[0].metadata.namespace' <<< "$controllers")
      echo "Reusing Argo Rollouts in $rollout_ns."
    else
      apis=$("$cli" api-resources -o name)
      if [[ $'\n'"$apis"$'\n' == *$'\nrollouts.argoproj.io\n'* ]]; then
        echo 'Rollouts APIs already exist without a supported controller. Inspect the existing installation before installing another.' >&2; exit 1
      fi
      "$cli" create namespace "$rollout_ns" --dry-run=client -o yaml | "$cli" apply -f -
      "$cli" apply --server-side -n "$rollout_ns" -f https://github.com/argoproj/argo-rollouts/releases/download/v1.10.2/install.yaml
    fi
  fi
  "$cli" wait --for=condition=Established crd/rollouts.argoproj.io crd/analysistemplates.argoproj.io crd/analysisruns.argoproj.io --timeout=180s
  "$cli" wait --for=create deployment/argo-rollouts -n "$rollout_ns" --timeout=300s
  "$cli" rollout status deployment/argo-rollouts -n "$rollout_ns" --timeout=300s
fi
