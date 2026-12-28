#!/bin/bash
set -euo pipefail
dnf install -y python3.11 python3.11-pip unzip 
install -d -o ec2-user /var/log/computefabric
mkdir -p /opt/computefabric
cd /opt/computefabric
aws s3 cp 's3://${bucket}/app/${version}/app.zip' app.zip --region us-east-1
unzip -o app.zip
python3.11 -m venv venv
venv/bin/pip install -r app/worker/requirements.txt
cp app/deploy/computefabric-worker.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now computefabric-worker
