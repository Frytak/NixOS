#!/usr/bin/env bash
set -euo pipefail

duration="${1:-infinity}"

exec systemd-inhibit \
    --what=sleep:idle \
    --who="stay-awake" \
    --why="Long-running task" \
    --mode=block \
    sleep "$duration"
