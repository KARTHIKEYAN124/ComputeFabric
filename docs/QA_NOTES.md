# Demo questions

## Foundations
|Component|Role and tradeoff|Demonstration|
|---|---|---|
|VPC|Isolates database and app tiers while allowing ingress in two zones. A flat default network loses tier boundaries.|Compare six subnet routes and security group sources.|
|NAT|Lets private hosts fetch packages without public addresses. Two gateways improve availability at higher cost.|Trace app default route and compare S3 endpoint route.|
|Terraform|Recreates resources declaratively. Console edits cause drift.|Run plan twice around apply and inspect state versions.|
|Pipeline|Checks changes and gates deployment. Manual CLI deployments depend on operator setup.|Open the main run and production review.|
|Runner|EC2 obtains temporary profile credentials. Hosted runners would need a separate authentication mechanism.|Start the instance and inspect runner labels and job logs.|

Live Phase 1 gate pending. Verify main creates the network and security groups.

## Core platform
|Component|Role and tradeoff|Demonstration|
|---|---|---|
|ALB|Routes HTTP by target health. DNS alone cannot test database readiness per request path.|Check healthy target count and stop Nginx.|
|API ASG|Maintains two stateless hosts and scales on requests or CPU. A single VM is a failure point.|Compare instance IDs before and after replacement.|
|Worker ASG|Pulls compute jobs privately. A fixed fleet wastes idle capacity.|View activity history during a burst.|
|SQS and DLQ|Durable independent deliveries survive restarts. Direct calls couple availability. Three unsuccessful deliveries isolate poison messages.|Inspect receive history and the failed row.|
|RDS|PostgreSQL transactions guard task ownership. Self-hosting adds backup work.|Inspect retention, encryption and task timestamps.|
|S3 and Glacier|Versioned results outlive workers. Local disks disappear on replacement. Archival trades retrieval time for storage cost.|Download a result and inspect lifecycle rules.|
|KMS|One rotating customer key gives control beyond service defaults.|Compare key ARNs on RDS, objects and SecureStrings.|
|CloudFront|HTTPS on a managed hostname avoids custom DNS. Dynamic responses bypass caching.|Follow HTTP redirect and check fresh stats.|

Live Phase 2 gate pending. Verify an HTTPS task completes and download its output.

## Scale and heal
|Component|Role and tradeoff|Demonstration|
|---|---|---|
|Step policy|Responds to visible work faster than a CPU-only policy and requires idle in-flight work before scale-in.|Inspect both alarm graphs and group activity.|
|fast_task|Small simulations bypass the pool. Lambda duration limits exclude heavy jobs.|Submit 10000 samples and check lane and worker ID.|
|reaper|EventBridge invokes cleanup every minute without a permanent daemon.|Inspect Lambda logs and DLQ notifications.|
|approval_request|Converts a capacity event into an emailed decision instead of raising costs automatically.|Keep backlog above 100 at normal capacity for three minutes.|
|approve|Checks SSM, updates the ceiling and audits the request. Direct console changes lack the application audit row.|Compare rejected token, approved response and approvals table.|
|SNS|Routes alerts without managing an SMTP server.|Confirm subscription and receive the failed task summary.|
|API Gateway|Provides a small HTTP endpoint independent of API hosts. A FastAPI route would share their lifecycle.|Check the GET route and Lambda invocation count.|

Live Phase 3 gate pending for scaling, interruption, poison delivery, replacement and approval.
