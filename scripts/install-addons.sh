#!/usr/bin/env bash
# Optional lab controllers. Called by install.sh after base installation succeeds.
set -euo pipefail
platform=${1:?Missing platform}
output=${2:?Missing render directory}
with_image_updater=${3:-false}
with_promoter=${4:-false}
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
