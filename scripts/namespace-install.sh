#!/usr/bin/env bash
# Retarget upstream namespaces and ServiceAccount binding subjects.
set -euo pipefail
namespace=${1:?Usage: namespace-install.sh NAMESPACE < upstream.yaml}
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
bash "$root/scripts/yaml.sh" json | jq --arg ns "$namespace" '
  {apiVersion:"v1",kind:"List",items:map(
    if .metadata.namespace == "argocd" then .metadata.namespace = $ns else . end |
    if .subjects then .subjects |= map(if .kind == "ServiceAccount" and .namespace == "argocd" then .namespace = $ns else . end) else . end |
    if .kind == "ConfigMap" and .metadata.name == "argocd-image-updater-config" then .data["argocd.namespace"] = $ns else . end)}'
