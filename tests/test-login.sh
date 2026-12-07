#!/usr/bin/env bash
# Exercise endpoint selection and login failures without cluster credentials.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/settings"
export LOGIN_TEST_LOG="$work/calls"
cat > "$work/bin/argocd" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$LOGIN_TEST_LOG"
if [[ "$1" == login && "${LOGIN_TEST_FAIL:-}" == true ]]; then exit 1; fi
MOCK
cat > "$work/bin/cluster-cli" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$LOGIN_TEST_LOG"
printf '%s' "${LOGIN_TEST_HOST-demo.example.test}"
MOCK
chmod +x "$work/bin/argocd" "$work/bin/cluster-cli"
export PATH="$work/bin:$PATH"
export KUBECTL=cluster-cli
printf '%s\n' '{"platform":"openshift","namespace":"custom-ns","instance":"custom"}' > "$work/settings/settings.json"
ARGOCD_SERVER=stale.example.test bash scripts/argocdlogin.sh --output "$work/settings" > /dev/null
grep -Fx 'get route custom-server -n custom-ns -o jsonpath={.spec.host}' "$LOGIN_TEST_LOG"
grep -Fx 'login demo.example.test --username admin --grpc-web --skip-test-tls' "$LOGIN_TEST_LOG"
grep -Fx 'account get-user-info --server demo.example.test --grpc-web' "$LOGIN_TEST_LOG"
: > "$LOGIN_TEST_LOG"
bash scripts/argocdlogin.sh --output "$work/settings" --server localhost:8080 --sso --insecure > /dev/null
[[ $(wc -l < "$LOGIN_TEST_LOG") == 2 ]]
grep -Fx 'login localhost:8080 --sso --grpc-web --skip-test-tls --insecure' "$LOGIN_TEST_LOG"
: > "$LOGIN_TEST_LOG"
if LOGIN_TEST_FAIL=true bash scripts/argocdlogin.sh --output "$work/settings" > /dev/null 2>&1; then
  echo 'Expected login failure' >&2; exit 1
fi
! grep -q 'get-user-info' "$LOGIN_TEST_LOG"
if LOGIN_TEST_HOST='' bash scripts/argocdlogin.sh --output "$work/settings" > /dev/null 2>&1; then
  echo 'Expected empty Route rejection' >&2; exit 1
fi
printf '%s\n' '{"platform":"kubernetes","namespace":"custom-ns"}' > "$work/settings/settings.json"
: > "$LOGIN_TEST_LOG"
if bash scripts/argocdlogin.sh --output "$work/settings" > "$work/error" 2>&1; then
  echo 'Expected Kubernetes endpoint requirement' >&2; exit 1
fi
[[ ! -s "$LOGIN_TEST_LOG" ]]
grep -F 'kubectl port-forward' "$work/error"
bash scripts/argocdlogin.sh --output "$work/settings" --server k8s.example.test > /dev/null
grep -Fx 'login k8s.example.test --username admin --grpc-web --skip-test-tls' "$LOGIN_TEST_LOG"
echo 'Login checks passed.'
