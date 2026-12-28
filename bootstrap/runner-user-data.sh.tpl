#!/bin/bash
set -euo pipefail
dnf install -y git python3.11 python3.11-pip zip unzip libicu jq
command -v aws || dnf install -y awscli-2
curl -fsSL https://releases.hashicorp.com/terraform/1.10.5/terraform_1.10.5_linux_amd64.zip -o tf.zip
unzip tf.zip -d /usr/local/bin
curl -fsSL https://github.com/terraform-linters/tflint/releases/download/v0.55.1/tflint_linux_amd64.zip -o lint.zip
unzip lint.zip -d /usr/local/bin
python3.11 -m venv /opt/checkov
/opt/checkov/bin/pip install checkov
ln -s /opt/checkov/bin/checkov /usr/local/bin/checkov
mkdir /opt/runner
cd /opt/runner
url=$(curl -fsSL https://api.github.com/repos/actions/runner/releases/latest | jq -r '.assets[].browser_download_url | select(contains("actions-runner-linux-x64-"))')
curl -fsSL "$url" | tar xz
chown -R ec2-user:ec2-user .
sudo -u ec2-user ./config.sh --unattended --url '${repo}' --token '${token}' --labels computefabric --name computefabric --replace
./svc.sh install ec2-user
./svc.sh start
