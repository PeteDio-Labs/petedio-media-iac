#!/usr/bin/env bash
# tf-plan-media.sh — run a local, read-only `terraform plan` for environments/media.
#
# A same-repo PR gets a plan comment from terraform-plan-pr.yml. Use this script for a PR that
# workflow refuses (it says so) and for a plan before you push. It never applies.
#
# Credentials resolve the way tf-state-repoint-media.sh resolves them: the Vault
# token comes from $VAULT_TOKEN, else from the Keychain (vault-root-token / vault-223)
# when VAULT_ALLOW_KEYCHAIN_ROOT=1 (PET-1060), and the
# MinIO, Proxmox and LXC key values come from kv/iac/*. They live only in this
# process's environment and are never printed.
#
# The full plan lands in $OUT (default /tmp/media-plan.txt); the summary prints.
# Bash 3.2-compatible: it runs on the Mac.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_DIR="$HERE/../environments/media"
OUT="${OUT:-/tmp/media-plan.txt}"

if [ -z "${AWS_ACCESS_KEY_ID:-}" ]; then
  [ -r "$HERE/../environments/media/vault-ca.crt" ] || { echo "missing environments/media/vault-ca.crt" >&2; exit 1; }
  ROOT_TOKEN="${VAULT_TOKEN:-}"
  if [ -z "$ROOT_TOKEN" ]; then
    [ "${VAULT_ALLOW_KEYCHAIN_ROOT:-}" = 1 ] || {
      echo "PET-1060: scripts no longer read the saved root token from the Keychain by default. Set VAULT_TOKEN to a tagged token from the iac repo scripts/mint-root-change-token.sh, or set VAULT_ALLOW_KEYCHAIN_ROOT=1 for this run." >&2; exit 1; }
    ROOT_TOKEN="$(security find-generic-password -s vault-root-token -a vault-223 -w 2>/dev/null)" || {
      echo "no Vault root token in the Keychain (vault-root-token / vault-223)" >&2; exit 1; }
  fi
  # The token goes to curl on stdin as a config line, never in its argument list, where
  # `ps` shows it to every user on the machine. printf is a shell builtin, so the token
  # is not in printf's argv either. -f turns an HTTP error into a failure, and the empty
  # check below then names the value that did not come back.
  vget() {
    printf 'header = "X-Vault-Token: %s"\n' "$ROOT_TOKEN" \
      | curl -sf -m 10 --cacert "$HERE/../environments/media/vault-ca.crt" -K - \
          "https://192.168.50.223:8200/v1/kv/data/iac/$1" \
      | python3 -c "import sys,json;print((json.load(sys.stdin).get('data',{}).get('data') or {}).get('$2',''))"
  }
  AWS_ACCESS_KEY_ID="$(vget minio access_key)"
  AWS_SECRET_ACCESS_KEY="$(vget minio secret_key)"
  TF_VAR_proxmox_api_token="$(vget proxmox api_token)"
  TF_VAR_ssh_public_key="$(vget lxc-ssh public_key)"
  export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY TF_VAR_proxmox_api_token TF_VAR_ssh_public_key
  unset ROOT_TOKEN
  [ -n "$AWS_ACCESS_KEY_ID" ] && [ -n "$AWS_SECRET_ACCESS_KEY" ] \
    && [ -n "$TF_VAR_proxmox_api_token" ] && [ -n "$TF_VAR_ssh_public_key" ] || {
    echo "could not read the keys from Vault; run: pet-secrets doctor" >&2; exit 1; }
  echo "credentials resolved from Vault"
fi

cd "$ENV_DIR"
echo "branch: $(git rev-parse --abbrev-ref HEAD) at $(git rev-parse --short HEAD)"
terraform init -input=false -reconfigure -upgrade -no-color </dev/null >"$OUT.init" 2>&1 || {
  tail -15 "$OUT.init"; echo "terraform init failed" >&2; exit 1; }
rc=0
terraform plan -input=false -no-color -lock=false -detailed-exitcode </dev/null >"$OUT" 2>&1 || rc=$?
grep -E '^Plan:|^No changes|will be (created|destroyed|updated in-place)|must be replaced|^Error' "$OUT" || true
echo "full plan: $OUT (exit $rc: 0 no changes, 2 changes, 1 error)"
[ "$rc" -ne 1 ]
