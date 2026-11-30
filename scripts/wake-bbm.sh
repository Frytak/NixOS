#!/usr/bin/env bash
set -euo pipefail

SECRETS_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/sops-nix/bbm-wol.env"

usage() {
    cat <<EOF
Usage: wake-bbm [IP] [PORT]

Send a Wake-on-LAN magic packet to BBM using credentials managed by sops-nix.

Arguments:
  IP      Override target IP address (default: from ${SECRETS_FILE})
  PORT    Override target UDP port (default: from ${SECRETS_FILE}, or 9)

Options:
  -h, --help    Show this help message and exit
EOF
}

case "${1:-}" in
    -h|--help)
        usage
        exit 0
        ;;
esac

if [[ ! -r "$SECRETS_FILE" ]]; then
    echo "Error: secrets file not found or unreadable: $SECRETS_FILE" >&2
    echo "Make sure sops-nix secrets are configured and enabled in users/frytak/sops.nix." >&2
    exit 1
fi

# shellcheck source=/dev/null
source "$SECRETS_FILE"

ip="${1:-${BBM_IP:?BBM_IP is not set in $SECRETS_FILE}}"
port="${2:-${BBM_PORT:-9}}"
mac="${BBM_MAC:?BBM_MAC is not set in $SECRETS_FILE}"

exec wakeonlan -i "$ip" -p "$port" "$mac"
