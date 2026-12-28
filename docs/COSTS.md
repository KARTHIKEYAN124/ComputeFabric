# Cost estimate for us-east-1

For a 730-hour month with two API servers and two workers on average, the selected infrastructure costs about **$129.03 per month before variable charges**. This is a planning estimate based on public AWS price files checked on 28 December 2026. It is not a bill or a saved AWS Pricing Calculator quote.

| Item | Basis | Monthly USD |
|---|---|---:|
| NAT gateway | 730 hours at $0.045 | 32.85 |
| ALB | 730 hours at $0.0225 | 16.43 |
| API and worker EC2 | 4 t3.micro at $0.0104 per hour | 30.37 |
| CI runner | 1 t3.small at $0.0208 per hour | 15.18 |
| Root disks | 52 GB gp3 at $0.08 | 4.16 |
| PostgreSQL | Single-AZ db.t3.micro at $0.018 per hour | 13.14 |
| Database storage | 20 GB gp3 at $0.115 | 2.30 |
| Public IPv4 | 4 at $0.005 per hour for runner, NAT and two ALB zones | 14.60 |

The unrounded subtotal is $129.027. Each additional continuously active worker adds about $8.23 including its disk. Allow extra for NAT processing, ALB capacity units, CPU credits, cross-zone transfer, S3 requests and objects, KMS, CloudFront, Lambda, SNS, EventBridge, CloudWatch logs, alarms and custom metrics. Credits, taxes and discounts are excluded. Stopping EC2 alone leaves other charges running.

Regional source files from [EC2 including NAT and EBS](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonEC2/current/us-east-1/index.csv), [RDS](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonRDS/current/us-east-1/index.csv), [ELB](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AWSELB/current/us-east-1/index.csv) and [VPC](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonVPC/current/us-east-1/index.csv) supply the on-demand rates. Recheck the [AWS Pricing Calculator](https://calculator.aws/) with measured traffic before presenting a full estimate.
