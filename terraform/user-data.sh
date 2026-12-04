#!/bin/bash
set -euo pipefail
systemctl enable --now amazon-ssm-agent
dnf install -y python3.11 python3.11-pip
install -d -m 0755 /opt/self-healing-infra
cd /opt/self-healing-infra
base64 -d <<< '${app}' > app.py
base64 -d <<< '${requirements}' > requirements.txt
base64 -d <<< '${unit}' > /etc/systemd/system/self-healing-infra.service
python3.11 -m venv .venv
.venv/bin/pip install --disable-pip-version-check -r requirements.txt
systemctl daemon-reload
systemctl enable --now self-healing-infra.service
