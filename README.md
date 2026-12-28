# ComputeFabric

[Open the portal](https://d2gn2exh1ivqks.cloudfront.net/) · [Deployment history](https://github.com/KARTHIKEYAN124/ComputeFabric/actions) · [Operator guide](docs/RUNBOOK.md) · [Evidence](docs/evidence/) · [Costs](docs/COSTS.md)

ComputeFabric accepts simulation, image and sales aggregation jobs. Its public classroom endpoint has no authentication. Use synthetic data only. Large batches consume lab credit.

## Architecture in us-east-1

```mermaid
flowchart TD
 Browser -->|HTTPS| CloudFront --> ALB
 ALB --> API[Private Nginx and FastAPI ASG]
 API --> DB[(RDS PostgreSQL tasks and leases)]
 API -->|small simulations| Fast[Lambda fast_task]
 Fast --> DB
 Fast --> S3
 Workers[EC2 worker ASG] -->|claim and heartbeat| DB
 Workers --> S3[Encrypted S3 inputs and results]
 Workers --> CW[CloudWatch]
 CW -->|scale| Workers
 CW --> SNS
 SNS --> Request[Lambda approval_request]
 Request --> Mail[Alerts mailbox]
 Mail -->|confirm through portal| API
 API --> Approve[Lambda approve]
 Approve --> Workers
 Approve --> DB
 EventBridge --> Reaper[Lambda reaper]
 Reaper --> DB
 Reaper --> SNS
 GitHub --> Runner[EC2 runner] --> Terraform
```

Academy denies SQS creation. SQL transactions and row locks provide persistent work dispatch. An expired lease can be reclaimed. Three failed attempts produce a failed row. The serverless path uses the same database. See [decisions](docs/DECISIONS.md) for exceptions and limitations.

## Try one job

```bash
url=https://d2gn2exh1ivqks.cloudfront.net
id=$(curl -fsS "$url/tasks" -H 'Content-Type: application/json' -d '{"type":"monte_carlo_pi","params":{"samples":10000}}' | jq -r .task_id)
curl -fsS "$url/tasks/$id"
```

Poll the last command until done. The result URL expires in ten minutes. Fetch the row again for a new link. Other types are image_resize and csv_aggregate. See /docs on the portal for the OpenAPI interface.

## Test locally

Use Python 3.11 in a virtual environment and Terraform 1.10.5. Run from the repository root.

```bash
pip install -r app/api/requirements.txt -r app/worker/requirements.txt -r lambdas/requirements.txt matplotlib httpx pytest ruff
python -m pytest -q tests
ruff check app lambdas loadtest tests
terraform -chdir=infra init -backend=false
terraform -chdir=infra validate
terraform -chdir=infra test
```

For the optional recovery integration test, start an isolated empty PostgreSQL 16 database on loopback port 55438 with the postgres user and database. Set CF_TEST_POSTGRES=1 and provide PGPASSWORD if necessary. This test writes the task schema and a synthetic row. Never run against a shared database.

Follow the [runbook](docs/RUNBOOK.md) for first deployment, session startup, load generation and teardown.
