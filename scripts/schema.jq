def strict:
  if .["x-kubernetes-preserve-unknown-fields"] then .
  else
    (if .["x-kubernetes-int-or-string"] then del(.type) | .anyOf = [{type:"integer"},{type:"string"}] else . end) |
    (if .properties then .properties |= with_entries(.value |= strict) | .additionalProperties //= false else . end) |
    (if (.additionalProperties | type) == "object" then .additionalProperties |= strict else . end) |
    (if (.items | type) == "object" then .items |= strict else . end)
  end;
[.[0].spec.versions[] | select(.served)][0].schema.openAPIV3Schema |
.properties.metadata = {type:"object"} |
strict | .properties.kind.enum = [$kind] | .required = ((.required // []) + ["kind"] | unique)
