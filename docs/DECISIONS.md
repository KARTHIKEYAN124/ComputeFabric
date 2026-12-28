# Architecture decisions

## Foundations
A single NAT reduces hourly costs but its zone is a shared failure point. Private S3 routes reduce reliance on it. Use the existing LabInstanceProfile and LabRole because the lab disallows IAM creation. Keep local bootstrap state separate from locked, versioned main state so teardown leaves CI available. Only trusted contributors may run code on the privileged runner. The deployed exceptions are recorded below.

## Core
CloudFront supplies the viewer certificate. HTTP to the ALB remains a lab limitation. The prefix list allows traffic from other CloudFront distributions too. Restrict demonstrations to trusted use and tear down promptly. The API has no authentication. Worker attempts use a claim UUID and a 50-second stale threshold because SQS can redeliver before the three-minute reaper. Standard tasks take at least three seconds to make backlog visible. Failed batch entries are marked failed. A crash between database commit and SQS submission can still leave queued rows. A transactional outbox would close that gap.

## Scale and heal
Use step scaling until live results justify backlog targeting. Step thresholds use offsets from 10. AWS step policies expose estimated instance warmup instead of simple scaling cooldown. The configured 60 and 120 seconds are warmup settings and cannot guarantee a 120-second interval between removals. The ASG ignores runtime maximum changes to preserve approvals. A changed normal maximum on existing infrastructure needs an explicit reset. Academy denied API Gateway creation. FastAPI serves a confirmation page. The email token travels in the URL fragment and is posted only after an explicit button click. A GET cannot raise capacity. Use a private test mailbox and avoid forwarding links. Production should use authenticated confirmation and short-lived single-use tokens.

## Academy deployment
DynamoDB CreateTable was denied. CI uses S3 native locking with Terraform 1.10.5. The lab denies GetBucketObjectLockConfiguration. Bootstrap buckets were configured via S3 APIs and application buckets use Terraform provisioners for creation and removal. The revised bootstrap uses native S3 locking and managed scripts for creation and deletion. It is validated locally but has not been applied to the live bootstrap. The security exceptions below apply only to this lab.

- CKV_AWS_103 CloudFront default certificate and HTTPS redirect serve the root API with one HTTP ALB origin in the lab.
- CKV_AWS_2 CloudFront default certificate and HTTPS redirect serve the root API with one HTTP ALB origin in the lab.
- CKV_AWS_174 CloudFront default certificate and HTTPS redirect serve the root API with one HTTP ALB origin in the lab.
- CKV_AWS_305 CloudFront default certificate and HTTPS redirect serve the root API with one HTTP ALB origin in the lab.
- CKV_AWS_310 CloudFront default certificate and HTTPS redirect serve the root API with one HTTP ALB origin in the lab.
- CKV2_AWS_20 CloudFront default certificate and HTTPS redirect serve the root API with one HTTP ALB origin in the lab.
- CKV2_AWS_42 CloudFront default certificate and HTTPS redirect serve the root API with one HTTP ALB origin in the lab.
- CKV_AWS_115 LabRole and limited concurrency quotas constrain Lambda features. SQS redrive covers task failures. No signer or tracing service provisioned.
- CKV_AWS_116 LabRole and limited concurrency quotas constrain Lambda features. SQS redrive covers task failures. No signer or tracing service provisioned.
- CKV_AWS_272 LabRole and limited concurrency quotas constrain Lambda features. SQS redrive covers task failures. No signer or tracing service provisioned.
- CKV_AWS_50 LabRole and limited concurrency quotas constrain Lambda features. SQS redrive covers task failures. No signer or tracing service provisioned.
- CKV_AWS_118 Short lab uses seven-day function logs and metrics to limit cost and avoid capturing sensitive approval URLs.
- CKV_AWS_129 Short lab uses seven-day function logs and metrics to limit cost and avoid capturing sensitive approval URLs.
- CKV_AWS_353 Short lab uses seven-day function logs and metrics to limit cost and avoid capturing sensitive approval URLs.
- CKV_AWS_354 Short lab uses seven-day function logs and metrics to limit cost and avoid capturing sensitive approval URLs.
- CKV2_AWS_30 Short lab uses seven-day function logs and metrics to limit cost and avoid capturing sensitive approval URLs.
- CKV_AWS_91 Short lab uses seven-day function logs and metrics to limit cost and avoid capturing sensitive approval URLs.
- CKV_AWS_86 Short lab uses seven-day function logs and metrics to limit cost and avoid capturing sensitive approval URLs.
- CKV_AWS_76 Short lab uses seven-day function logs and metrics to limit cost and avoid capturing sensitive approval URLs.
- CKV2_AWS_11 Short lab uses seven-day function logs and metrics to limit cost and avoid capturing sensitive approval URLs.
- CKV_AWS_338 Short lab uses seven-day function logs and metrics to limit cost and avoid capturing sensitive approval URLs.
- CKV_AWS_150 Disposable lab requires immediate teardown without final snapshots.
- CKV_AWS_293 Disposable lab requires immediate teardown without final snapshots.
- CKV2_AWS_60 Disposable lab requires immediate teardown without final snapshots.
- CKV_AWS_157 Single-zone lab cost target and SSM password authentication per assignment.
- CKV_AWS_161 Single-zone lab cost target and SSM password authentication per assignment.
- CKV_AWS_158 Lab uses default service encryption where available and default KMS policy. SNS lacks customer encryption and is limited to lab alerts.
- CKV_AWS_173 Lab uses default service encryption where available and default KMS policy. SNS lacks customer encryption and is limited to lab alerts.
- CKV_AWS_26 Lab uses default service encryption where available and default KMS policy. SNS lacks customer encryption and is limited to lab alerts.
- CKV2_AWS_64 Lab uses default service encryption where available and default KMS policy. SNS lacks customer encryption and is limited to lab alerts.
- CKV_AWS_260 Explicit SG references and CloudFront managed prefix list restrict ingress. Default group remains unused.
- CKV2_AWS_5 Explicit SG references and CloudFront managed prefix list restrict ingress. Default group remains unused.
- CKV2_AWS_12 Explicit SG references and CloudFront managed prefix list restrict ingress. Default group remains unused.
- CKV_AWS_309 Lambda checks the SSM approval token instead of an API Gateway authorizer.
- CKV_AWS_337 Plain parameters only contain service names and endpoints. Secrets use SecureString.
- CKV2_AWS_34 Plain parameters only contain service names and endpoints. Secrets use SecureString.
- CKV_AWS_68 No WAF budget or custom edge headers for this temporary classroom deployment.
- CKV2_AWS_28 No WAF budget or custom edge headers for this temporary classroom deployment.
- CKV2_AWS_47 No WAF budget or custom edge headers for this temporary classroom deployment.
- CKV2_AWS_32 No WAF budget or custom edge headers for this temporary classroom deployment.
- CKV_AWS_300 Small results use single PUT requests without multipart uploads.
- CKV_AWS_374 Course users access the dashboard internationally without a geographic allowlist.
- CKV_AWS_378 ALB and Nginx use HTTP as specified, with TLS terminating at CloudFront.
- CKV_AWS_382 All outbound access is required by section 6.2 for dynamic package mirrors and AWS endpoints.
- CKV_AWS_394 Six subnets select only the first two available zones as required. Check plan for subnet replacements if zones change.
Academy denied sqs:CreateQueue on the DLQ. The academy_sql_queue default uses PostgreSQL SKIP LOCKED leases, priority ordering and worker-published queue metrics. The API invokes Lambda asynchronously for small simulations. EC2 can reclaim queued fast work after 30 seconds. Three failed attempts mark a row failed. The reaper publishes failed task IDs to SNS and sets alerted_at after successful publication. Set academy_sql_queue=false only on an empty stack where SQS is available.
Academy explicitly denies StartInstanceRefresh. CI updates the launch template for new instances and uses Systems Manager for sequential in-place application updates on existing hosts.
