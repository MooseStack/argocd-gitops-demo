# Replace only known configuration values; application Go templates stay literal.
def strings($s; $controller; $prefix):
  walk(if type == "string" then
    if . == "https://github.com/MooseStack/argocd-gitops-demo.git" then $s.repo_url
    elif . == "main" then $s.revision
    elif . == "CHANGE_ME" then $s.gpg_key_id
    elif . == "argocd-gitops-demo-argocd-application-controller" then $controller
    elif . == "argocd-gitops-demo-applicationset-controller" then $prefix + "-applicationset-controller"
    elif . == "argocd-gitops-demo-argocd-server" then (if $s.platform == "kubernetes" then "argocd-server" else $s.instance + "-argocd-server" end)
    elif . == "argocd-gitops-demo-argocd-notifications-controller" then (if $s.platform == "kubernetes" then "argocd-notifications-controller" else $s.instance + "-argocd-notifications-controller" end)
    elif . == "argocd-gitops-demo-promoter-apiserver-tls" then $s.instance + "-promoter-apiserver-tls"
    else . end
  elif type == "object" then
    with_entries(if (.key == "namespace" or .key == "argocd.argoproj.io/managed-by") and
      (.value == "argocd" or .value == "openshift-gitops") then .value = $s.namespace else . end)
  else . end);
($settings[0]) as $s |
(if $s.platform == "kubernetes" then "argocd" else $s.instance end) as $prefix |
(if $s.platform == "kubernetes" then "argocd-application-controller" else $s.instance + "-argocd-application-controller" end) as $controller |
map(strings($s; $controller; $prefix) |
  if .kind == "Namespace" and $s.platform == "kubernetes" then del(.metadata.labels["argocd.argoproj.io/managed-by"]) else . end |
  if .kind == "ArgoCD" then .metadata.name = $s.instance else . end |
  if .kind == "ScmProvider" then .spec.github.appID = $s.github_app_id | .spec.github.installationID = $s.github_installation_id else . end |
  if .kind == "GitRepository" then
    ($s.repo_url | sub("[?#].*$"; "") | sub("^[a-zA-Z]+://[^/]+/"; "") | sub("\\.git$"; "") | split("/")) as $repo |
    .spec.github.owner = $repo[0] | .spec.github.name = $repo[1]
  else . end) | {resources: .}
