#!/usr/bin/env bash
GREEN='\x1b[1;32m'
RED='\x1b[1;31m'
NC='\x1b[0m'

# Default to the current hostname, so the host does not have to be passed every time.
HOST="${1:-$(hostname)}"

cd /etc/nixos || {
    echo -e "${RED}[Failed to change directory to /etc/nixos]${NC}"
    exit 1
}

git add .

if git diff --staged --quiet; then
    echo "No new changes to commit."
else
    git commit -m "Auto-commit: $(date)" > /dev/null
    echo -e "${GREEN}[Committed current configuration]${NC}"
fi

echo -e "${GREEN}[Rebuilding NixOS configuration for ${HOST}]${NC}"

if [[ "${NO_INHIBIT:-0}" == "1" ]]; then
    BUILD_CMD=(nh os switch . -H "${HOST}")
else
    BUILD_CMD=(systemd-inhibit --what=sleep:idle \
        --who="NixOS rebuild" \
        --why="Long NixOS rebuild for ${HOST}" \
        --mode=block \
        nh os switch . -H "${HOST}")
fi

if "${BUILD_CMD[@]}"; then
    echo -e "${GREEN}[System rebuilt successfully]${NC}"
else
    echo -e "${RED}[System rebuild failed]${NC}"
    exit 1 
fi
