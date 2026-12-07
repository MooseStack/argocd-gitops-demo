#!/usr/bin/env bash
# Configure the local Argo CD CLI using the rendered demo settings.
set -euo pipefail
usage() {
  echo 'Usage: bash scripts/argocdlogin.sh [--output DIR] [--server HOST[:PORT]] [--sso] [--insecure]'
  echo 'Discovers the OpenShift Route; Kubernetes requires --server.'
  echo 'Prompts for the admin password, or uses browser login with --sso.'
  echo 'Use --insecure only for a trusted lab endpoint with an untrusted certificate.'
}
output=rendered
server=''
auth=(--username admin)
tls=()
while (($#)); do
  case "$1" in
    --output) output=${2:?Missing output directory}; shift 2;;
    --server) server=${2:?Missing server hostname}; shift 2;;
    --sso) auth=(--sso); shift;;
    --insecure) tls=(--insecure); shift;;
    --help|-h) usage; exit 0;;
    *) usage >&2; exit 1;;
  esac
done
for dependency in jq argocd; do
  command -v "$dependency" >/dev/null || { echo "Missing required command: $dependency" >&2; exit 1; }
done
[[ -f "$output/settings.json" ]] || {
  echo 'Run bash scripts/setup.sh --config demo.local.yaml first (or select --output DIR).' >&2; exit 1;
}
platform=$(jq -er '.platform | select(. == "openshift" or . == "kubernetes")' "$output/settings.json")
ns=$(jq -er '.namespace | strings | select(length > 0)' "$output/settings.json")
if [[ -z "$server" ]]; then
  if [[ "$platform" == kubernetes ]]; then
    echo 'Pass --server HOST[:PORT] for your Argo CD endpoint.' >&2
    echo "For a local connection, run in another terminal: kubectl port-forward -n '$ns' svc/argocd-server 8080:443" >&2
    echo 'Then run: bash scripts/argocdlogin.sh --server localhost:8080 --insecure (plus --output DIR if needed).' >&2
    exit 1
  fi
  cli=${KUBECTL:-oc}
  command -v "$cli" >/dev/null || { echo "Missing required command: $cli" >&2; exit 1; }
  instance=$(jq -er '.instance | strings | select(length > 0)' "$output/settings.json")
  server=$("$cli" get route "$instance-server" -n "$ns" -o jsonpath='{.spec.host}')
  [[ -n "$server" ]] || { echo 'The Argo CD Route has no hostname; supply --server HOST[:PORT].' >&2; exit 1; }
fi
# Use the selected endpoint even when a previous connection is exported.
unset ARGOCD_SERVER
echo "Connecting to https://$server"
# The TLS detection probe uses native gRPC and can stall behind Routes.
# These endpoints use HTTPS; skip detection while retaining certificate checks.
argocd login "$server" "${auth[@]}" --grpc-web --skip-test-tls "${tls[@]}"
argocd account get-user-info --server "$server" --grpc-web "${tls[@]}"
echo 'CLI login saved. Retry your Argo CD command.'
echo 'If ARGOCD_SERVER is set in your shell, unset it to use this saved connection.'
