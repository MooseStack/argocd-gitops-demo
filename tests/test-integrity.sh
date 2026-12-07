#!/usr/bin/env bash
# Check key selection, persistence, and failures without a cluster or personal keyring.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/repo" "$work/bin"
cp -R "$root/scripts" "$root/labs" "$root/install" "$work/repo/"
cd "$work/repo"
export INTEGRITY_TEST_LOG="$work/commands"
export INTEGRITY_TEST_KEY=0123456789ABCDEF0123456789ABCDEF01234567
key_id=${INTEGRITY_TEST_KEY: -16}
cat > "$work/bin/gpg" <<'BASH'
#!/usr/bin/env bash
set -eu
printf 'gpg %s\n' "$*" >> "$INTEGRITY_TEST_LOG"
case " $* " in
  *' --quick-generate-key '*) echo "[GNUPG:] KEY_CREATED P $INTEGRITY_TEST_KEY";;
  *' --list-secret-keys '*)
    [[ "${!#}" == "$INTEGRITY_TEST_KEY" || "${!#}" == "${INTEGRITY_TEST_KEY: -16}" ]]
    printf 'sec:%s:3072:1:89ABCDEF01234567:1:0:::::scSC:::+:\nfpr:::::::::%s:\n' "${INTEGRITY_TEST_VALIDITY:-u}" "$INTEGRITY_TEST_KEY";;
  *' --export '*) printf 'demo-public-key\n';;
  *) exit 1;;
esac
BASH
cat > "$work/bin/argocd" <<'BASH'
#!/usr/bin/env bash
set -eu
printf 'argocd %s\n' "$*" >> "$INTEGRITY_TEST_LOG"
case "$1 $2" in
  'account get-user-info') [[ "${INTEGRITY_TEST_LOGIN:-yes}" == yes ]];;
  'gpg add')
    [[ "${INTEGRITY_TEST_IMPORT:-yes}" == yes ]]
    [[ "$3" == --from && $(cat "$4") == demo-public-key ]];;
  *) exit 1;;
esac
BASH
chmod +x "$work/bin/gpg" "$work/bin/argocd"
export PATH="$work/bin:$PATH"
run() { bash scripts/configure-integrity.sh --platform kubernetes --output "$work/output" "$@" > /dev/null; }
run
grep -q -- '--quick-generate-key .* rsa3072 sign 1d$' "$INTEGRITY_TEST_LOG"
[[ $(cat "$work/output/.integrity-key-id") == "$key_id" ]]
jq -e --arg key "$key_id" '.gpg_key_id == $key' "$work/output/settings.json" >/dev/null
# Reruns and ordinary renders keep the same key; explicit/profile settings win.
: > "$INTEGRITY_TEST_LOG"
run
if grep -q -- '--quick-generate-key' "$INTEGRITY_TEST_LOG"; then exit 1; fi
bash scripts/render.sh --platform kubernetes --output "$work/output" > /dev/null
jq -e --arg key "$key_id" '.gpg_key_id == $key' "$work/output/settings.json" >/dev/null
printf 'gpg_key_id: "AAAAAAAAAAAAAAAA"\n' > profile.yaml
bash scripts/render.sh --config profile.yaml --platform kubernetes --output "$work/output" > /dev/null
jq -e '.gpg_key_id == "AAAAAAAAAAAAAAAA"' "$work/output/settings.json" >/dev/null
bash scripts/render.sh --config profile.yaml --platform kubernetes --output "$work/output" --gpg-key-id BBBBBBBBBBBBBBBB > /dev/null
jq -e '.gpg_key_id == "BBBBBBBBBBBBBBBB"' "$work/output/settings.json" >/dev/null
# Explicit existing keys resolve to a full fingerprint without generation.
: > "$INTEGRITY_TEST_LOG"
run --gpg-key-id "${INTEGRITY_TEST_KEY: -16}"
if grep -q -- '--quick-generate-key' "$INTEGRITY_TEST_LOG"; then exit 1; fi
# Expired keys never reach the import; failed imports leave the saved key alone.
: > "$INTEGRITY_TEST_LOG"
if INTEGRITY_TEST_VALIDITY=e run 2>/dev/null; then exit 1; fi
if grep -q 'argocd gpg add' "$INTEGRITY_TEST_LOG"; then exit 1; fi
replacement=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
if INTEGRITY_TEST_KEY=$replacement INTEGRITY_TEST_IMPORT=no run --gpg-key-id "$replacement" 2>/dev/null; then exit 1; fi
[[ $(cat "$work/output/.integrity-key-id") == "$key_id" ]]
# Missing login fails before touching the keyring or creating output.
: > "$INTEGRITY_TEST_LOG"
if INTEGRITY_TEST_LOGIN=no run 2>/dev/null; then exit 1; fi
if grep -q '^gpg ' "$INTEGRITY_TEST_LOG"; then exit 1; fi
echo 'Source integrity checks passed (mock GnuPG and Argo CD).'
