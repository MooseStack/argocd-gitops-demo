# Add demo namespace access without replacing an existing instance's access lists.
def append_csv($old; $new):
  (($old // "" | split(",")) + ($new | split(","))) |
  map(gsub("^\\s+|\\s+$"; "") | select(length > 0)) | unique | join(",");
if $platform == "kubernetes" then
  .[0] as $before | .[1] as $patch |
  if $reuse then
    if $name == "argocd-cm" then
      # Existing tracking and impersonation settings apply to all tenants.
      if $enable_impersonation then {data:{"application.sync.impersonation.enabled":"true"}} else {data:{}} end
    else
      $patch |
      del(.data["applicationsetcontroller.enable.scm.providers"], .data["applicationsetcontroller.enable.tokenref.strict.mode"]) |
      .data["application.namespaces"] = append_csv($before.data["application.namespaces"]; .data["application.namespaces"]) |
      .data["applicationsetcontroller.namespaces"] = append_csv($before.data["applicationsetcontroller.namespaces"]; .data["applicationsetcontroller.namespaces"])
    end
  else $patch end
else
  .[0].spec as $before | .[1].spec as $demo |
  {spec: ($demo |
    .sourceNamespaces = (($before.sourceNamespaces // []) + .sourceNamespaces | unique) |
    .applicationSet.sourceNamespaces = (($before.applicationSet.sourceNamespaces // []) + .applicationSet.sourceNamespaces | unique) |
    .applicationSet.extraCommandArgs = ((($before.applicationSet.extraCommandArgs // []) | map(select(startswith("--enable-progressive-syncs") | not))) + .applicationSet.extraCommandArgs | unique) |
    .notifications.sourceNamespaces = (($before.notifications.sourceNamespaces // []) + .notifications.sourceNamespaces | unique) |
    # Preserve existing RBAC before the installer adds its current user.
    # Keep login, tracking, and global impersonation unchanged on reuse.
    if $reuse then del(.server, .resourceTrackingMethod, .extraConfig) | .rbac = ($before.rbac // {}) else . end |
    if $enable_impersonation then .extraConfig["application.sync.impersonation.enabled"] = "true" else . end)}
end
