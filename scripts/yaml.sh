#!/usr/bin/env bash
# Use Helm's YAML parser/serializer so helpers need only Helm and jq.
# json: YAML documents on stdin -> JSON array. yaml: {resources: [...]} -> YAML documents.
set -euo pipefail
mode=${1:-json}
[[ "$mode" == json || "$mode" == yaml ]] || { echo 'Usage: yaml.sh json|yaml' >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/templates"
printf 'apiVersion: v2\nname: yaml-helper\nversion: 0.1.0\n' > "$work/Chart.yaml"
cat > "$work/input.yaml"
if [[ "$mode" == json ]]; then
  cat > "$work/templates/result.yaml" <<'TPL'
{{- $objects := list -}}
{{- range regexSplit "(?m)^---[ \t]*\r?$" (.Files.Get "input.yaml") -1 -}}
  {{- if trim . -}}
    {{- $obj := fromYaml . -}}
    {{- if hasKey $obj "Error" }}{{ fail (get $obj "Error") }}{{ end -}}
    {{- if $obj }}{{ $objects = append $objects $obj }}{{ end -}}
  {{- end -}}
{{- end -}}
{{ dict "resources" $objects | toJson }}
TPL
else
  cat > "$work/templates/result.yaml" <<'TPL'
{{- $input := fromYaml (.Files.Get "input.yaml") -}}
{{- if hasKey $input "Error" }}{{ fail (get $input "Error") }}{{ end -}}
{{ range $input.resources }}
---
{{ toYaml . }}
{{ end }}
TPL
fi
helm template yaml-helper "$work" > "$work/result"
if [[ "$mode" == json ]]; then
  sed '/^# Source: yaml-helper\//d; /^---$/d' "$work/result" | jq .resources
else
  sed '/^# Source: yaml-helper\//d' "$work/result"
fi
