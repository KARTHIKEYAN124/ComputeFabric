# ComputeFabric demonstration evidence

All times below are UTC on 28 December 2026. Data comes from the live Academy stack unless explicitly marked local.

## Elasticity

[Scaling chart](scaling.png) · [Throughput chart](throughput.png) · [CloudWatch CSV](metrics.csv) · [Dashboard time-lapse](dashboard.mp4)

The 30 one-minute intervals from 19:08 through 19:37 contain 1,101 reported completions and a peak of 76 completions per minute. At 19:11 the mean visible backlog reached 1,090.5 jobs. The pool grew from one worker to four. It returned through three and two to one at 19:36. The graph covers all activity in the interval including demos. It does not isolate a single load generator invocation. The video samples the end of processing and scale-in every five seconds, played at five frames per second.

A blank metric cell indicates no sample. Completion totals treat missing lane counts as zero. The SQL dead-letter metric began during rollout and measures failures awaiting notification. The dashboard counts retained failed rows, including those already reported.

## Reliability

- [API replacement log](api-healing.jsonl) records 15 probes. After Nginx stopped, the healthy set dropped to one at 19:23:57. A new host restored two healthy targets at 19:27:29. Each sampled public health response was 200. This is sampled availability.
- [Poison task](poison.jsonl) shows the injected failure and three retries. [Checks](checks.json) include reaper logs and CloudWatch notification delivery totals for the SNS topic. They do not prove that a particular email was read.
- [Fast simulation](fast-task.json) records the Lambda worker identity, simulation result, zero retries and successful S3 download.
- [Local recovery test](../../tests/test_sql_recovery.py) used an isolated PostgreSQL 16 container. A second worker claimed an expired task once, completed it with retry_count 1 and could not claim it again. The test substitutes object storage and metrics. No live EC2 worker was deliberately terminated.
- A bad approval token returned 403. The positive approval test uses mocked AWS and database clients. No live spending limit was raised. The destroy and rebuild exercise is documented in the [runbook](../RUNBOOK.md) and deliberately deferred.
