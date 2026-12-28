# Operator runbook

## Fresh account only

Use a private repository with trusted contributors and a dedicated Academy account in us-east-1. Confirm LabRole, LabInstanceProfile and the default VPC exist. Install AWS CLI v2, Terraform 1.10.5, Python 3.11 with boto3, GitHub CLI and jq. Supply current Academy credentials through the normal shared credentials file or AWS_SHARED_CREDENTIALS_FILE. Keep the bootstrap state private and backed up. It contains sensitive user data.

```bash
aws sts get-caller-identity
repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)
export TF_VAR_github_repo_url="https://github.com/$repo"
export TF_VAR_github_runner_token=$(gh api -X POST "repos/$repo/actions/runners/registration-token" --jq .token)
terraform -chdir=bootstrap init
terraform -chdir=bootstrap plan
terraform -chdir=bootstrap apply
unset TF_VAR_github_runner_token
gh variable set TF_STATE_BUCKET -b "$(terraform -chdir=bootstrap output -raw state_bucket)"
gh variable set ARTIFACTS_BUCKET -b "$(terraform -chdir=bootstrap output -raw artifacts_bucket)"
gh variable set ALERT_EMAIL
```

Configure the production environment with a teammate as required reviewer when available. The current single-owner repository lacks that gate. Confirm the runner is online. Dispatch Deploy on main. Verify the smoke job and CloudFront URL in the summary. Confirm the subscription email from SNS. Terraform uses native S3 locking. Never expose plan files, tokens or presigned URLs in public recordings.

## Resume an existing session

Start Academy, refresh credentials, then run bash scripts/lab-start.sh from the original bootstrap working directory. Check both API targets and the worker group. Verify /health and /stats. Do not initialize a second bootstrap in the same account. If an instance fails, inspect cloud-init-output.log and journalctl for computefabric-api or computefabric-worker using Systems Manager.

## Demonstration

1. Show /stats and the CloudWatch ComputeFabric dashboard. Submit a small simulation and inspect worker_id, result and retry count.
2. Run Load test with 1000 mixed jobs and a 35-minute window. Watch visible jobs, in-flight jobs and workers. Download the PNG and CSV artifacts. Use the existing evidence during a short presentation.
3. For an isolated failure exercise, first verify two healthy targets. Stop Nginx on only one through Systems Manager. Observe the target leave service and a fresh instance become healthy. Restore Nginx if automatic replacement does not start.
4. Demonstrate the isolated expired lease test from README. A real worker termination requires a disposable pool and a task known to be running. Preserve the before and after task row, instance IDs and retry count.
5. Submit one poison task. Wait for three attempts and inspect the failed row, reaper logs and confirmed mailbox. Check junk mail and SNS subscription status if absent.
6. Only a designated cost owner should approve a capacity change. Inspect the alarm, open the email and confirm the limit only if authorized. Check approvals and ASG MaxSize. Restore the normal maximum after the queue drains. Never share approval links.

## Destructive rehearsal on a disposable deployment only

Record the starting URL, health, deployment commit and task count. Save external copies of any needed data. The Destroy workflow requires the exact input destroy. It removes the main stack including database and object versions. It leaves bootstrap and the runner. Verify empty main state before running Deploy on the same commit, confirming the new email subscription and submitting all three task types. Save both run URLs and the new portal address. The current live stack must be preserved. No destructive rehearsal has been performed.

For final retirement after main state is empty, the bootstrap owner can run terraform -chdir=bootstrap destroy with the original state. Review the plan before confirming. This deletes versioned state history and build artifacts. KMS deletion has a seven-day waiting period.
