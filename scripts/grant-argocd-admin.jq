# Add the installing OpenShift user without replacing existing policy or scopes.
if $user == "" or ($user | test("[,\r\n]")) then
  error("OpenShift username must be nonempty and contain no commas or newlines")
else . end |
"g, \($user), role:admin" as $rule |
.spec.rbac.policy = (
  (.spec.rbac.policy // "") |
  if split("\n") | any(gsub("^\\s+|\\s+$"; "") == $rule) then .
  else . + (if . == "" or endswith("\n") then "" else "\n" end) + $rule + "\n" end
) |
.spec.rbac.scopes = (
  (.spec.rbac.scopes // "[groups]") |
  if test("^\\s*\\[.*\\]\\s*$") | not then
    error("Expected Argo CD RBAC scopes to be an inline list")
  elif test("(^|[\\[,\\s\"'])preferred_username([\\],\\s\"']|$)") then .
  else (if test("\\[\\s*\\]") then "" else ", " end) as $separator |
    sub("\\]\\s*$"; $separator + "preferred_username]") end
)
