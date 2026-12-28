# ComputeFabric: Build Specification for Claude Code

This file is the single source of truth for building ComputeFabric. Read it fully before writing any code. Build in the phase order given in section 12 and stop at each phase gate to verify before moving on.

---

## 1. What we are building

ComputeFabric is an elastic, self-healing distributed computing platform on AWS.

- Users submit compute tasks through a web portal or REST API over HTTPS.
- Tasks are stored in a database and placed on a message queue.
- A pool of EC2 workers pulls tasks from the queue, processes them and writes results to S3.
- The worker pool scales up and down automatically with the queue backlog.
- Interrupted tasks are retried automatically. Tasks that keep failing move to a dead-letter queue and raise an alert.
- Unhealthy servers are replaced automatically. Actions that raise cost need a human approval by email.
- The entire platform is defined in Terraform and deployed by a CI/CD pipeline. It can be destroyed and rebuilt from zero.

This is a university Cloud Computing course project. Grading rewards breadth and correctness of cloud services, scaling with proof, security, serverless, load testing and Infrastructure as Code with a pipeline. Application code should stay small and simple. Infrastructure quality matters most.

---

## 2. Hard constraints (AWS Academy lab environment)

These are non-negotiable. Violating them will make the deployment fail in the lab.

1. **Region:** `us-east-1` only. Hardcode it as the Terraform default.
2. **No IAM resource creation.** Do NOT write any `aws_iam_role`, `aws_iam_user`, `aws_iam_policy`, `aws_iam_role_policy_attachment`, `aws_iam_instance_profile` or `aws_iam_openid_connect_provider` resources. Instead use the existing lab objects through data sources:
   ```hcl
   data "aws_iam_role" "lab" { name = "LabRole" }
   data "aws_iam_instance_profile" "lab" { name = "LabInstanceProfile" }
   ```
   - EC2 instances (API, workers, CI runner) use `LabInstanceProfile`.
   - Lambda functions use `data.aws_iam_role.lab.arn` as their execution role.
3. **Temporary credentials.** Lab credentials expire every session. Never store AWS keys in the repo or in CI secrets for normal operation. The pipeline runs on a self-hosted runner on EC2 that gets credentials from its instance profile.
4. **Small instance types only:** `t3.micro` for all EC2 (runner may use `t3.small` if builds are slow), `db.t3.micro` for RDS.
5. **Tag everything** with `Project = "ComputeFabric"` and `ManagedBy = "Terraform"` using the provider `default_tags` block.
6. **Cost control:** the stack must be fully destroyable with one pipeline job. No resource may have deletion protection enabled. RDS uses `skip_final_snapshot = true` and `deletion_protection = false`.
7. **Fallbacks:** if a service is blocked in the lab, use the fallback listed in section 13 instead of stopping. Document any fallback used in `docs/DECISIONS.md`.

---

## 3. Tech stack

| Layer | Choice |
|---|---|
| IaC | Terraform >= 1.6, AWS provider ~> 5.0 |
| Terraform state | S3 bucket + DynamoDB lock table (created by the bootstrap stack) |
| CI/CD | GitHub Actions on a self-hosted runner. Also provide an equivalent `.gitlab-ci.yml` |
| OS | Amazon Linux 2023, AMI from SSM parameter `/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64` |
| API | Python 3.11, FastAPI, Uvicorn, behind Nginx on port 80 |
| Workers | Python 3.11, boto3, Pillow, run as a systemd service |
| Database | Amazon RDS PostgreSQL (db.t3.micro), driver `psycopg` (v3) on EC2, `pg8000` (pure Python) in Lambda |
| Queue | Amazon SQS standard queues |
| Serverless | AWS Lambda, Python 3.11 |
| Dashboard | Single static HTML page served by the API, using Chart.js from a CDN |
| Load testing | Python script (`httpx`, async) plus a metrics exporter using `matplotlib` |
| Linting and security scan | `terraform fmt`, `terraform validate`, `tflint`, `checkov`, `ruff`, `pytest` |

---

## 4. Repository layout

Create exactly this structure:

```
computefabric/
  SPEC.md                      this file
  README.md                    how to bootstrap, deploy, test and destroy
  bootstrap/                   one-time stack, applied manually from CloudShell or a laptop
    main.tf                    state bucket, lock table, CI runner EC2
    variables.tf
    outputs.tf
    runner-user-data.sh.tpl    installs Terraform, Python, AWS CLI, GitHub runner
  infra/                       main stack, applied by the pipeline
    backend.tf
    providers.tf
    variables.tf
    outputs.tf
    main.tf                    wires the modules together
    modules/
      network/                 VPC, subnets, IGW, NAT, route tables, S3 gateway endpoint
      security/                security groups, KMS key, SSM parameters
      data/                    RDS, S3 buckets, lifecycle rules
      queue/                   SQS task queue, fast queue, DLQ
      api/                     ALB, target group, launch template, API ASG
      workers/                 launch template, worker ASG, scaling policies, alarms
      edge/                    CloudFront distribution
      serverless/              Lambda functions, EventBridge rule, API Gateway, SNS
      monitoring/              CloudWatch dashboard and alarms
  app/
    api/                       FastAPI app
      main.py
      db.py
      models.py
      routes_tasks.py
      routes_stats.py
      static/dashboard.html
      requirements.txt
    worker/
      worker.py
      tasks/
        image_resize.py
        csv_aggregate.py
        monte_carlo.py
      requirements.txt
    common/
      config.py                reads settings from SSM Parameter Store and env vars
      schema.sql
    deploy/
      nginx.conf
      computefabric-api.service
      computefabric-worker.service
      user-data-api.sh.tpl
      user-data-worker.sh.tpl
  lambdas/
    fast_task/handler.py
    reaper/handler.py
    approval_request/handler.py
    approve/handler.py
    requirements.txt           pg8000
  loadtest/
    submit.py
    export_metrics.py
    sample_data/               small sample images and a CSV generator script
  tests/
    test_tasks.py
    test_api.py
  .github/workflows/
    ci.yml
    deploy.yml
    loadtest.yml
    destroy.yml
  .gitlab-ci.yml
  docs/
    DECISIONS.md               design choices, alternatives, fallbacks used
    QA_NOTES.md                per component: what it does, why, alternatives (for the exam Q&A)
    RUNBOOK.md                 start of session, deploy, demo, destroy
```

---

## 5. Bootstrap stack (`bootstrap/`)

Applied once by a human with lab credentials (AWS CloudShell is easiest). Uses local state, which is fine because it is small and rarely changes.

Creates:

1. **S3 bucket** for Terraform state: versioning on, SSE-S3 encryption, public access fully blocked, `force_destroy = true`.
2. **DynamoDB table** for state locking: partition key `LockID` (string), on-demand billing.
3. **S3 bucket** for build artifacts (`computefabric-artifacts-<suffix>`): app zip and Lambda zips are uploaded here by the pipeline.
4. **CI runner EC2 instance** (`t3.micro` or `t3.small`) in the default VPC public subnet:
   - Instance profile `LabInstanceProfile`.
   - Security group with no inbound rules (the runner only makes outbound connections to GitHub).
   - User data installs: git, Python 3.11, pip, AWS CLI v2, Terraform (pinned version), tflint, checkov, zip, and the GitHub Actions runner.
   - The runner registration token is passed as a Terraform variable `github_runner_token` (marked `sensitive`) and the repo URL as `github_repo_url`. Labels: `self-hosted,linux,computefabric`.
   - The runner is installed as a service so it restarts after the lab resumes.

Outputs: state bucket name, lock table name, artifacts bucket name, runner instance ID.

Also write `scripts/lab-start.sh` that starts the runner instance (`aws ec2 start-instances`) and waits until it is running. Document in `RUNBOOK.md` that this must be run at the start of every lab session.

---

## 6. Main stack (`infra/`)

`backend.tf` uses the S3 backend with the bootstrap bucket and DynamoDB table (passed with `-backend-config` in CI, never hardcoded with account IDs).

### 6.1 `network` module

- VPC `10.20.0.0/16`, DNS support and hostnames enabled.
- 2 Availability Zones (first two from `data.aws_availability_zones`).
- Public subnets: `10.20.0.0/24`, `10.20.1.0/24`.
- Private app subnets: `10.20.10.0/24`, `10.20.11.0/24`.
- Private data subnets: `10.20.20.0/24`, `10.20.21.0/24`.
- Internet gateway, public route table with `0.0.0.0/0` to the IGW.
- **One NAT gateway** in the first public subnet (cost tradeoff, documented in `DECISIONS.md`), private route tables with `0.0.0.0/0` to the NAT.
- S3 **gateway VPC endpoint** attached to the private route tables (free, reduces NAT traffic).

### 6.2 `security` module

Security groups (least privilege, reference other SGs instead of CIDRs where possible):

| SG | Inbound | From |
|---|---|---|
| `alb` | TCP 80 | CloudFront origin-facing managed prefix list (`com.amazonaws.global.cloudfront.origin-facing`) |
| `api` | TCP 80 | `alb` SG |
| `worker` | none | |
| `lambda` | none | |
| `rds` | TCP 5432 | `api`, `worker`, `lambda` SGs |

All SGs allow all outbound.

KMS:
- One customer managed KMS key with alias `alias/computefabric`, key rotation enabled, `deletion_window_in_days = 7`. Used for S3 results bucket, RDS storage and SSM SecureString parameters.

SSM Parameter Store (all under `/computefabric/`):
- `db/password` (SecureString, value from `random_password`, 24 characters, no special characters that break URLs).
- `db/host`, `db/name`, `db/user`, `queue/task_url`, `queue/fast_url`, `queue/dlq_url`, `bucket/results`, `bucket/inputs`, `asg/worker_name`, `approval/token` (SecureString, random 32 characters).

The app reads configuration from these parameters at startup. No secrets in user data or environment variables.

### 6.3 `data` module

- **RDS PostgreSQL** 16, `db.t3.micro`, 20 GB gp3, in a DB subnet group over the two private data subnets.
  - `storage_encrypted = true` with the KMS key.
  - `backup_retention_period = 7`, `backup_window = "02:00-03:00"`, `maintenance_window = "sun:03:30-sun:04:30"`.
  - `multi_az` controlled by variable `rds_multi_az` (default `false`, set `true` for the failover demo).
  - `publicly_accessible = false`, `skip_final_snapshot = true`, `deletion_protection = false`.
- **S3 inputs bucket**: sample images and CSVs for tasks. Encrypted with KMS, public access blocked, `force_destroy = true`.
- **S3 results bucket**: task outputs under `results/<task_id>/`. Encrypted with KMS, versioning on, public access blocked, `force_destroy = true`.
  - Lifecycle rule: transition `results/` objects to `GLACIER` after 30 days, expire noncurrent versions after 30 days.
- Upload the contents of `loadtest/sample_data/` into the inputs bucket with `aws_s3_object` (or document a `aws s3 sync` step in the deploy pipeline).

### 6.4 `queue` module

- `computefabric-tasks` standard queue: visibility timeout 60 s, message retention 1 day, long polling `receive_wait_time_seconds = 20`, SSE enabled.
- `computefabric-fast` standard queue: same settings, visibility timeout 30 s.
- `computefabric-dlq`: retention 4 days.
- Redrive policy on both main queues: `maxReceiveCount = 3` to the DLQ.

### 6.5 `api` module

- Internet-facing **ALB** in the public subnets, SG `alb`, HTTP listener on port 80 forwarding to the target group.
- Target group on port 80, health check path `/health`, healthy threshold 2, unhealthy threshold 2, interval 15 s.
- **Launch template**: AL2023 AMI, `t3.micro`, `LabInstanceProfile`, SG `api`, IMDSv2 required, encrypted root volume, user data from `app/deploy/user-data-api.sh.tpl`.
- **API Auto Scaling group** in private app subnets: min 2, desired 2, max 4, `health_check_type = "ELB"`, grace period 120 s, target tracking on `ALBRequestCountPerTarget` (target 200) plus CPU 60 percent.
- Instance refresh configured (`min_healthy_percentage = 50`) so the pipeline can roll out new app versions.

### 6.6 `workers` module

- **Launch template**: same base as API, SG `worker`, user data from `user-data-worker.sh.tpl`.
- **Worker Auto Scaling group** in private app subnets: min 1, desired 1, `max_size` from variable `worker_max_normal` (default 4). `health_check_type = "EC2"`.
- Hard ceiling variable `worker_max_ceiling` (default 10) used only by the approval flow.
- **Scaling (primary: step scaling with CloudWatch alarms on the queue)**:
  - Scale-out alarm: `ApproximateNumberOfMessagesVisible` on `computefabric-tasks` > 10 for 1 datapoint of 60 s. Step policy: +1 instance when 10 to 50 messages, +2 when 50 to 200, +3 when over 200. Cooldown 60 s.
  - Scale-in alarm: `ApproximateNumberOfMessagesVisible` = 0 AND `ApproximateNumberOfMessagesNotVisible` = 0 for 3 datapoints of 60 s (use a metric math expression `m1 + m2`). Step policy: -1 instance. Cooldown 120 s.
- **Stretch goal (after phase 3 works):** replace with target tracking on a custom metric "backlog per instance" = `ApproximateNumberOfMessagesVisible / GroupInServiceInstances` using `customized_metric_specification` with metric math, target 10. Keep step scaling in git history and document the comparison in `DECISIONS.md`.
- Enable ASG group metrics collection (`GroupInServiceInstances`, `GroupDesiredCapacity`) for the charts.

### 6.7 `edge` module

- **CloudFront distribution** with the ALB as a custom origin (`origin_protocol_policy = "http-only"`).
- `viewer_protocol_policy = "redirect-to-https"`, default CloudFront certificate.
- Cache policy: `CachingDisabled` managed policy for `/api/*` and `/tasks*`; `CachingOptimized` for `/static/*`.
- Origin request policy `AllViewerExceptHostHeader`.
- Allowed methods GET, HEAD, OPTIONS, PUT, POST, PATCH, DELETE.
- Output the CloudFront domain name as the public URL.

### 6.8 `serverless` module

All Lambda functions: Python 3.11, role `data.aws_iam_role.lab.arn`, packaged as zips built by the pipeline and uploaded to the artifacts bucket. Functions that talk to RDS run in the private app subnets with SG `lambda`.

| Function | Trigger | Behaviour |
|---|---|---|
| `fast_task` | SQS event source mapping on `computefabric-fast`, batch size 1 | Runs small `monte_carlo_pi` tasks (samples <= 1,000,000), writes the result to S3, updates RDS status. Raises on failure so SQS retries. |
| `reaper` | EventBridge schedule `rate(1 minute)` | Finds tasks with status `running` whose `heartbeat_at` is older than 3 minutes and sets them back to `queued` with `retry_count + 1` (SQS redelivers the message after the visibility timeout). Reads up to 10 messages from the DLQ, marks those tasks `failed`, deletes the DLQ messages, publishes a summary to SNS. |
| `approval_request` | SNS topic `computefabric-capacity` (fed by a CloudWatch alarm) | Sends an email through the `computefabric-alerts` SNS topic with an approval link: `https://<api-gateway-url>/approve?token=<token>`. |
| `approve` | API Gateway HTTP API route `GET /approve` | Checks the token against SSM `/computefabric/approval/token`, then calls `autoscaling:UpdateAutoScalingGroup` to raise the worker ASG `max_size` to `worker_max_ceiling`. Returns a small HTML confirmation page. Writes an audit row to RDS table `approvals`. |

SNS:
- Topic `computefabric-alerts` with an email subscription to variable `alert_email` (the subscriber must confirm the email once).
- Topic `computefabric-capacity` subscribed by the `approval_request` Lambda.

API Gateway:
- HTTP API with one route `GET /approve` integrated with the `approve` Lambda.

### 6.9 `monitoring` module

CloudWatch alarms:
- `dlq-not-empty`: DLQ `ApproximateNumberOfMessagesVisible` > 0, action to `computefabric-alerts`.
- `workers-at-capacity`: worker ASG `GroupInServiceInstances` >= `worker_max_normal` AND task queue visible messages > 100 for 3 minutes (metric math), action to `computefabric-capacity`.
- `alb-5xx`: ALB `HTTPCode_Target_5XX_Count` > 10 in 5 minutes, action to `computefabric-alerts`.
- `api-unhealthy-hosts`: target group `UnHealthyHostCount` > 0 for 2 minutes, action to `computefabric-alerts`.

CloudWatch dashboard `ComputeFabric` with widgets: queue visible and in-flight messages, worker ASG in-service instances, custom metric `ComputeFabric/TasksCompleted`, ALB request count, ALB 5xx, RDS CPU.

---

## 7. Database schema (`app/common/schema.sql`)

Applied idempotently by the API on startup (`CREATE TABLE IF NOT EXISTS`).

```sql
CREATE TABLE IF NOT EXISTS tasks (
  id            UUID PRIMARY KEY,
  type          TEXT NOT NULL CHECK (type IN ('image_resize','csv_aggregate','monte_carlo_pi')),
  params        JSONB NOT NULL DEFAULT '{}',
  status        TEXT NOT NULL CHECK (status IN ('queued','running','done','failed')),
  lane          TEXT NOT NULL CHECK (lane IN ('standard','fast')),
  retry_count   INT  NOT NULL DEFAULT 0,
  worker_id     TEXT,
  result_key    TEXT,
  result_summary JSONB,
  error         TEXT,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  started_at    TIMESTAMPTZ,
  heartbeat_at  TIMESTAMPTZ,
  finished_at   TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_tasks_status ON tasks(status);
CREATE INDEX IF NOT EXISTS idx_tasks_created ON tasks(created_at);

CREATE TABLE IF NOT EXISTS approvals (
  id          SERIAL PRIMARY KEY,
  action      TEXT NOT NULL,
  old_value   INT,
  new_value   INT,
  approved_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  source_ip   TEXT
);
```

All timestamps are UTC and set by the database (`now()`), not by the client or worker clocks.

---

## 8. Application

### 8.1 API (`app/api`)

Endpoints (all JSON unless noted):

| Method and path | Behaviour |
|---|---|
| `GET /health` | Returns `{"status":"ok"}` with 200 if the DB connection works, else 503. Used by the ALB. |
| `POST /tasks` | Body `{"type": "...", "params": {...}}`. Validates with Pydantic, inserts a row with status `queued`, sends `{"task_id": "..."}` to the fast queue if it qualifies (`monte_carlo_pi` with `samples <= 1000000`) else to the task queue. Returns 202 with the task ID. |
| `POST /tasks/batch` | Body `{"count": N, "type": "...", "params": {...}}` or `{"count": N, "mix": true}`. N max 2000. Uses `send_message_batch` in groups of 10. Returns the list of task IDs. Used by the load generator and the dashboard "Submit burst" button. |
| `GET /tasks/{id}` | Returns the task row. For `done` tasks includes a presigned S3 URL (valid 10 minutes) for the result. |
| `GET /tasks?status=&limit=` | Latest tasks, default limit 50. |
| `GET /stats` | Counts by status, queue depth (visible, in-flight, DLQ) from `get_queue_attributes`, worker ASG desired and in-service counts from `describe_auto_scaling_groups`, tasks completed in the last 5 minutes. Cached for 3 seconds in memory. |
| `GET /` | Serves `static/dashboard.html`. |

Dashboard page:
- Tiles: queued, running, done, failed, queue depth, DLQ depth, workers in service.
- A line chart (Chart.js) of queue depth and worker count, polling `/stats` every 5 seconds, keeping the last 15 minutes in memory.
- Buttons: "Submit 100 tasks", "Submit 1,000 tasks", "Submit 1 poison task" (sets `params.fail = true`).
- A table of the 20 latest tasks with status and links to results.

Nginx (`app/deploy/nginx.conf`): listens on 80, proxies to Uvicorn on `127.0.0.1:8000`, passes `X-Forwarded-For`, `client_max_body_size 5m`.

Systemd units restart on failure (`Restart=always`, `RestartSec=3`).

### 8.2 Worker (`app/worker/worker.py`)

Main loop:

1. `receive_message` from the task queue, `MaxNumberOfMessages=1`, `WaitTimeSeconds=20`.
2. Load the task row. If it is already `done`, delete the message and continue (idempotency).
3. Conditional update to `running`: `UPDATE tasks SET status='running', worker_id=%s, started_at=now(), heartbeat_at=now() WHERE id=%s AND status IN ('queued','running')`.
4. Start a heartbeat thread that every 20 seconds updates `heartbeat_at` and calls `change_message_visibility` to extend the timeout by 60 seconds, so long tasks are not redelivered while healthy.
5. Run the task function. If `params.fail` is true, raise an exception (poison task for the DLQ demo).
6. Upload the result to `s3://<results>/results/<task_id>/...`, set status `done`, `finished_at = now()`, `result_key`, `result_summary`.
7. Delete the SQS message. Publish custom metric `ComputeFabric/TasksCompleted` (value 1, dimension `Lane=standard`); batch metric calls where possible.
8. On exception: stop the heartbeat, write `error`, set status back to `queued`, increment `retry_count`, and do NOT delete the message (SQS redelivers it; after 3 receives it goes to the DLQ).
9. Handle SIGTERM gracefully: finish or release the current task, then exit (ASG scale-in sends SIGTERM through systemd on shutdown).

`worker_id` = EC2 instance ID from IMDSv2.

### 8.3 Task types (`app/worker/tasks/`)

Each task should take roughly 3 to 8 seconds on a `t3.micro` so the queue builds up visibly during demos. Each accepts an optional `params.extra_ms` that adds a sleep, for tuning demo timing.

| Type | Params | Work | Result |
|---|---|---|---|
| `image_resize` | `input_key`, `sizes` (default `[1280, 640, 320]`), `watermark` (default `"ComputeFabric"`) | Download image from inputs bucket, resize to each width with Pillow keeping aspect ratio, add a text watermark | One JPEG per size; summary with sizes and bytes |
| `csv_aggregate` | `rows` (default 200,000), `seed` | Generate a synthetic sales CSV in memory (date, region, product, amount), group by region and product, compute sum, mean, count | JSON summary and the aggregated CSV |
| `monte_carlo_pi` | `samples` (default 5,000,000), `seed` | Estimate pi by random sampling (use NumPy if installed, else pure Python in chunks) | JSON with estimate, error vs `math.pi`, duration |

The same task functions are imported by the `fast_task` Lambda for `monte_carlo_pi`. Keep them free of AWS calls so they can be unit-tested.

### 8.4 User data templates

`user-data-api.sh.tpl` and `user-data-worker.sh.tpl` must:

1. Install `python3.11`, `python3.11-pip`, `nginx` (API only).
2. Download `s3://<artifacts>/app/<version>/app.zip` (version passed as a Terraform variable `app_version`, default `latest`).
3. Unzip to `/opt/computefabric`, create a venv, install the right `requirements.txt`.
4. Install and enable the systemd unit and (API) the Nginx config.
5. Log to `/var/log/computefabric/` and also to journald.

Changing `app_version` changes the launch template, and the pipeline triggers an instance refresh.

---

## 9. CI/CD pipeline

All jobs use `runs-on: [self-hosted, linux, computefabric]`. AWS credentials come from the runner's instance profile; there are no AWS secrets in the repo.

Repository variables (not secrets): `TF_STATE_BUCKET`, `TF_LOCK_TABLE`, `ARTIFACTS_BUCKET`, `ALERT_EMAIL`.

### 9.1 `ci.yml` (on pull request and on push to any branch)

1. `terraform fmt -check -recursive`
2. `terraform init -backend=false` and `terraform validate` in `infra/`
3. `tflint --recursive`
4. `checkov -d infra --quiet` (soft fail allowed only for checks listed with reasons in `docs/DECISIONS.md`)
5. `ruff check app lambdas loadtest tests`
6. `pytest tests`
7. On pull requests only: `terraform init` with backend, `terraform plan -no-color`, post the plan summary as a PR comment.

### 9.2 `deploy.yml` (on push to `main`, plus manual `workflow_dispatch`)

1. Run everything in `ci.yml` steps 1 to 6.
2. Build artifacts: zip `app/` into `app.zip`; build each Lambda zip with dependencies (`pip install -r lambdas/requirements.txt -t build/<fn>`); upload all to `s3://$ARTIFACTS_BUCKET/app/$GITHUB_SHA/` and `.../lambdas/$GITHUB_SHA/`.
3. `terraform apply -auto-approve -var app_version=$GITHUB_SHA -var alert_email=$ALERT_EMAIL` in `infra/`. Use a GitHub `environment: production` with a required reviewer so a teammate approves the apply.
4. Start an instance refresh on the API and worker ASGs and wait for it to finish (poll `describe-instance-refreshes`, timeout 15 minutes).
5. Smoke test against the CloudFront URL: `GET /health` returns 200, `POST /tasks` with a small `monte_carlo_pi` returns 202, and polling `GET /tasks/{id}` reaches `done` within 120 seconds. Fail the job otherwise.
6. Write the public URL and the dashboard link to the job summary.

### 9.3 `loadtest.yml` (manual `workflow_dispatch`)

Inputs: `count` (default 1000), `mix` (default true), `duration_minutes` (default 20).
1. Run `loadtest/submit.py` against the CloudFront URL.
2. Wait until the queue is empty or the duration passes.
3. Run `loadtest/export_metrics.py` to pull CloudWatch data for the test window and draw PNG charts.
4. Upload the PNGs and a CSV of the raw metrics as workflow artifacts.

### 9.4 `destroy.yml` (manual `workflow_dispatch`)

Input `confirm` must equal `destroy` or the job exits. Runs `terraform destroy -auto-approve` in `infra/`. The bootstrap stack is never destroyed by the pipeline.

### 9.5 `.gitlab-ci.yml`

Provide the same stages (`validate`, `plan`, `deploy`, `smoke`, `loadtest`, `destroy`) for a GitLab runner registered on the same EC2 instance with tag `computefabric`. `deploy` uses `when: manual` on `main` as the approval gate; `loadtest` and `destroy` are manual.

---

## 10. Load testing and charts (`loadtest/`)

`submit.py`:
- Arguments: `--url`, `--count`, `--mix`, `--type`, `--batch-size` (default 50), `--rate` (batches per second, default 2).
- Uses `POST /tasks/batch`. Prints submitted counts and timing.
- Mode `--waves`: three bursts (300, then 1,000 after 5 minutes, then 300 after 10 minutes) to show scaling up, down and up again.

`export_metrics.py`:
- Arguments: `--start`, `--end` (ISO times, default last 30 minutes), `--out` (default `loadtest/out/`).
- Uses `cloudwatch.get_metric_data` at 60-second resolution for: task queue visible messages, in-flight messages, DLQ visible messages, worker ASG `GroupInServiceInstances`, `ComputeFabric/TasksCompleted` sum.
- Produces `scaling.png` (queue depth and worker count on one time axis, two y-axes), `throughput.png` (tasks completed per minute) and `metrics.csv`.

---

## 11. Tests (`tests/`)

- `test_tasks.py`: each task function runs with small params and returns the expected keys; `monte_carlo_pi` with 1,000,000 samples is within 0.01 of pi; poison flag raises.
- `test_api.py`: request validation (unknown type rejected with 422, `count` over 2000 rejected), and lane routing logic (fast vs standard) as a pure function. Mock AWS and DB calls; no real AWS in unit tests.

---

## 12. Build order and phase gates

Build and verify phase by phase. Do not start a phase until the previous gate passes. After each phase, update `docs/QA_NOTES.md` and `docs/DECISIONS.md`.

### Phase 1: Foundations
- Bootstrap stack, runner online, `ci.yml` green.
- `network` and `security` modules, deployed by `deploy.yml`.
- **Gate:** pushing to `main` deploys the VPC, subnets, NAT and SGs through the pipeline with no manual console steps.

### Phase 2: Core platform
- `data`, `queue`, `api`, `workers`, `edge` modules; API, worker and the 3 task types.
- **Gate:** a task submitted through the CloudFront URL reaches `done` and its result is downloadable; the smoke test job passes.

### Phase 3: Scale and heal
- Worker scaling policies, DLQ handling, `reaper`, `fast_task`, approval flow, SNS alerts, monitoring alarms, KMS encryption verified, RDS backups configured.
- **Gate:**
  1. Submitting 1,000 tasks scales workers above 1 and back to 1 after the queue empties.
  2. Terminating a worker mid-task still ends with that task `done` (`retry_count` 1).
  3. A poison task ends in the DLQ, is marked `failed`, and an alert email arrives.
  4. Stopping Nginx on one API instance gets it replaced by the ASG.

### Phase 4: Prove and present
- `loadtest.yml`, charts, CloudWatch dashboard, `RUNBOOK.md`, final `QA_NOTES.md`.
- **Gate:** a full run of destroy, deploy and load test works from a clean state, and the charts are produced as artifacts.

---

## 13. Lab fallbacks

| If blocked | Use instead |
|---|---|
| Customer managed KMS key | AWS managed keys (`aws/s3`, `aws/rds`, `aws/ssm`) |
| CloudFront | ALB only over HTTP; document HTTPS as the gap and the ACM option in `DECISIONS.md` |
| API Gateway | Serve `/approve` from the FastAPI app instead, still checking the SSM token |
| Lambda in VPC | Move `reaper` logic into a systemd timer on one API instance; keep `fast_task` out of the VPC writing only to S3 and SQS |
| DynamoDB lock table | Terraform S3 native locking (`use_lockfile = true`, Terraform >= 1.10) |
| NAT gateway | VPC interface endpoints for SQS, SSM, CloudWatch, Autoscaling plus the S3 gateway endpoint |
| Self-hosted runner cannot register | GitHub-hosted runner with the session's temporary keys as secrets (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`), refreshed each session |

---

## 14. Coding rules

- Keep application code small and readable. No frameworks beyond those listed in section 3.
- No secrets, account IDs or credentials in the repo. Everything comes from SSM, Terraform outputs or instance metadata.
- Every Terraform module has `variables.tf`, `outputs.tf` and a short `README.md` stating what it creates, why, and the alternatives considered.
- Use `for_each` over `count` for named resources. Pin provider and Terraform versions.
- Every resource must be destroyable by `terraform destroy` without manual cleanup.
- Log in structured JSON (task ID, worker ID, event) so CloudWatch Logs Insights can filter it.
- Do not use em dashes in any documentation or UI text.

---

## 15. Documentation for the exam (`docs/QA_NOTES.md`)

For each component (VPC, NAT, ALB, API ASG, worker ASG, scaling policy, SQS and DLQ, RDS, S3 and Glacier, KMS, CloudFront, each Lambda, SNS, API Gateway, CloudWatch, Terraform, pipeline, runner), write:

1. What it does in this system.
2. Why it was chosen.
3. Alternatives considered and why they were not used.
4. How to show it working in the demo.

Also include a short section answering: "What is cloud computing?", the difference between IaaS, PaaS and SaaS, elasticity vs fault tolerance, stateless vs stateful servers (our API is stateless; state lives in RDS and SQS), and persistent message-oriented communication (SQS).

---

## 16. Definition of done

- [ ] `deploy.yml` builds the full stack from an empty account (after bootstrap) with no console steps.
- [ ] Dashboard reachable over HTTPS through CloudFront.
- [ ] All 3 task types complete successfully.
- [ ] Worker pool scales out under load and back in when idle, shown in `scaling.png`.
- [ ] Killed-worker recovery, DLQ alert, API self-healing and approval flow all demonstrated.
- [ ] RDS and S3 encrypted; RDS backups on; Glacier lifecycle rule in place.
- [ ] `destroy.yml` removes everything.
- [ ] `README.md`, `RUNBOOK.md`, `DECISIONS.md` and `QA_NOTES.md` complete.
