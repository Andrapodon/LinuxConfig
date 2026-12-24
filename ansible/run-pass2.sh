#!/usr/bin/env bash
# ==============================================================================
# RAM-only Ansible Pass 2 Bootstrap via Vaultwarden (rbw)
# Fetches shared + per-host Secure Notes into /dev/shm (tmpfs), deep-merges
# nested YAML dicts so per-host overrides never clobber shared keys, runs
# ansible-playbook, and wipes /dev/shm automatically on exit.
# ==============================================================================
set -euo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

FOLDER="Homelab"
SHARED_ENTRY="homelab-shared.yml"
HOST_ENTRY="homelab-host-$(uname -n).yml"
SKIP_HOST=0
EXTRA_ARGS=()

usage() {
    cat <<'EOF'
Usage: ./run-pass2.sh [OPTIONS] [-- ANSIBLE_PLAYBOOK_ARGS...]

Pulls Vaultwarden (rbw) Secure Notes into RAM (/dev/shm), deep-merges them,
and runs `ansible-playbook playbook.yml -e @<merged.yml>` without ever
writing plaintext secrets to SSD.

Options:
  --folder <name>   Vaultwarden folder name (default: Homelab; "" for any)
  --shared <entry>  Shared YAML note name (default: homelab-shared.yml)
  --host <entry>    Per-host YAML note name (default: homelab-host-<hostname>.yml)
  --skip-host       Only fetch and apply the shared note
  -h, --help        Show this help message and exit

Optional environment variables:
  HEADSCALE_AUTHKEY One-time Headscale pre-auth key injected into RAM merge

Examples:
  ./run-pass2.sh
  ./run-pass2.sh --check --diff --tags homelab_access
  HEADSCALE_AUTHKEY="hskey-..." ./run-pass2.sh --tags homelab_access
  ./run-pass2.sh -- -e target_user=marc
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --folder)
            [ $# -ge 2 ] || { echo "[!] --folder requires a value" >&2; exit 2; }
            FOLDER="$2"
            shift 2
            ;;
        --shared)
            [ $# -ge 2 ] || { echo "[!] --shared requires a value" >&2; exit 2; }
            SHARED_ENTRY="$2"
            shift 2
            ;;
        --host)
            [ $# -ge 2 ] || { echo "[!] --host requires a value" >&2; exit 2; }
            HOST_ENTRY="$2"
            shift 2
            ;;
        --skip-host)
            SKIP_HOST=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --)
            shift
            EXTRA_ARGS+=("$@")
            break
            ;;
        *)
            EXTRA_ARGS+=("$1")
            shift
            ;;
    esac
done

for cmd in rbw jq python3 ansible-playbook; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "[!] Missing required command: $cmd" >&2
        exit 1
    fi
done

if ! rbw unlocked >/dev/null 2>&1; then
    echo "[*] Unlocking Vaultwarden (rbw)..."
    rbw unlock
fi

echo "[*] Syncing Vaultwarden vault..."
rbw sync

TMPDIR="$(mktemp -d /dev/shm/linuxconfig-pass2.XXXXXX)"
cleanup() {
    rm -rf "$TMPDIR"
}
trap cleanup EXIT INT TERM

fetch_note() {
    local entry="$1"
    local dest="$2"
    local required="${3:-1}"
    local cmd_args=(rbw get --raw)
    if [ -n "$FOLDER" ]; then
        cmd_args+=(--folder "$FOLDER")
    fi
    cmd_args+=("$entry")

    local raw=""
    if ! raw="$("${cmd_args[@]}" 2>/dev/null)"; then
        if [ -n "$FOLDER" ] && raw="$(rbw get --raw "$entry" 2>/dev/null)"; then
            :
        elif [ "$required" -eq 1 ]; then
            echo "[!] Required Vaultwarden note not found: ${FOLDER:+$FOLDER/}$entry" >&2
            return 1
        else
            return 1
        fi
    fi

    local notes=""
    notes="$(printf '%s' "$raw" | jq -r '.notes // empty')"
    if [ -z "$notes" ]; then
        if [ "$required" -eq 1 ]; then
            echo "[!] Vaultwarden note is empty (store YAML in the Notes field): ${FOLDER:+$FOLDER/}$entry" >&2
            return 1
        fi
        return 1
    fi

    printf '%s\n' "$notes" > "$dest"
    chmod 600 "$dest"
    return 0
}

SHARED_FILE="$TMPDIR/shared.yml"
HOST_FILE="$TMPDIR/host.yml"
MERGED_FILE="$TMPDIR/merged_vars.yml"

echo "[*] Fetching ${FOLDER:+$FOLDER/}$SHARED_ENTRY into RAM..."
fetch_note "$SHARED_ENTRY" "$SHARED_FILE" 1

INPUT_FILES=("$SHARED_FILE")
if [ "$SKIP_HOST" -eq 0 ]; then
    if fetch_note "$HOST_ENTRY" "$HOST_FILE" 0; then
        echo "[*] Fetching ${FOLDER:+$FOLDER/}$HOST_ENTRY into RAM..."
        INPUT_FILES+=("$HOST_FILE")
    else
        echo "[i] Optional per-host note not found (${FOLDER:+$FOLDER/}$HOST_ENTRY); continuing with shared note only."
    fi
fi

python3 - "$MERGED_FILE" "${INPUT_FILES[@]}" <<'PYEOF'
import os
import sys
from pathlib import Path
import yaml

def deep_merge(base: dict, override: dict) -> dict:
    out = dict(base)
    for k, v in override.items():
        if k in out and isinstance(out[k], dict) and isinstance(v, dict):
            out[k] = deep_merge(out[k], v)
        else:
            out[k] = v
    return out

out_path = Path(sys.argv[1])
merged: dict = {}
for raw_path in sys.argv[2:]:
    data = yaml.safe_load(Path(raw_path).read_text(encoding="utf-8"))
    if data is None:
        continue
    if not isinstance(data, dict):
        raise SystemExit(f"[!] YAML note {raw_path} must be a mapping at top level")
    merged = deep_merge(merged, data)

env_authkey = os.environ.get("HEADSCALE_AUTHKEY", "").strip()
if env_authkey:
    merged = deep_merge(merged, {"homelab_access": {"headscale": {"auth_key": env_authkey}}})

out_path.write_text(yaml.safe_dump(merged, sort_keys=False), encoding="utf-8")
os.chmod(out_path, 0o600)
PYEOF

# Pre-create ansible.log as target user so running ansible-playbook via sudo
# keeps user ownership, and authenticate sudo once up front so pam_u2f on
# /etc/pam.d/sudo does not block per-task become prompts.
touch "$SCRIPT_DIR/ansible.log"

echo "[*] Running ansible-playbook playbook.yml with RAM-merged Vaultwarden vars..."
if [ "$(id -u)" -eq 0 ]; then
    ANSIBLE_BECOME_ASK_PASS=False ansible-playbook playbook.yml -e "@$MERGED_FILE" "${EXTRA_ARGS[@]}"
else
    echo "[*] Authenticating once via sudo (touch Nitrokey or enter password)..."
    sudo env ANSIBLE_BECOME_ASK_PASS=False ansible-playbook playbook.yml -e "@$MERGED_FILE" "${EXTRA_ARGS[@]}"
fi
