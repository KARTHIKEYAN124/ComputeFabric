#!/usr/bin/env bash
set -euo pipefail
export AWS_DEFAULT_REGION=us-east-1
id=$(terraform -chdir=bootstrap output -raw runner_instance_id)
aws ec2 start-instances --instance-ids "$id"
aws ec2 wait instance-running --instance-ids "$id"
