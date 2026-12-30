#!/usr/bin/env bash
set -euo pipefail
service=${1:-self-healing-infra.service}
if [[ "$service" != self-healing-infra.service ]]; then
    echo "This drill accepts only the lab service." >&2
    exit 2
fi

# Resolve sudo before timing so a password prompt cannot inflate the result.
sudo -v
python3 "$(dirname "$0")/measure_service.py"
