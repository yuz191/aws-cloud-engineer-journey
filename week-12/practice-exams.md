# SAA-C03 Practice Exams

I used the two free full-length SAA-C03 sets from CertOcean (65 questions each). For every hard question I write one sentence on why the right answer is right.

| # | Date | Source | Score | Weakest domain |
| --- | --- | --- | --- | --- |
| 1 | 2026-12-16 | [CertOcean Set 1](https://certocean.com/practice-tests/aws-solutions-architect-associate) | 52/65 (80%) | Secure Architectures |
| 2 | 2026-12-16 | [CertOcean Set 2](https://certocean.com/practice-tests/aws-solutions-architect-associate/set-2) | 57/65 (88%) | High-Performing Architectures |

## Exam 1 - hard questions

| Q | Topic | Why the right answer is right |
| --- | --- | --- |
| 2 | SQS FIFO ordering per account | A FIFO queue with the account ID as the message group ID keeps each account in order and dedupes, while different groups still run in parallel. |
| 7 | gp2 to gp3 for IOPS | gp3 lets you set IOPS and throughput separately from size, and Elastic Volumes changes it online, so I don't pay for extra GiB just to get IOPS like with gp2. |
| 8 | S3 lifecycle tiers | Standard-IA keeps instant access across AZs for days 30-90, and Deep Archive is the cheapest class that still meets a 12-hour restore. |
| 18 | Savings Plans across families/Regions/Fargate | Only a Compute Savings Plan follows usage across instance families, Regions, Graviton and Fargate; an EC2 Instance Savings Plan is locked to one family in one Region. |
| 33 | Static IPs for UDP | An NLB supports UDP and can use one Elastic IP per subnet, so partners get fixed addresses; an ALB has neither UDP nor static IPs. |
| 36 | Third-party firewall fleet | Gateway Load Balancer is built for inline appliances: it health checks them, scales the fleet, and is reached through GWLB endpoints in the route tables. |
| 38 | KMS key rotation | Automatic rotation adds new key material under the same key ID and keeps the old material for decryption, so nothing has to be re-encrypted. |
| 39 | Idle dev databases | Aurora Serverless v2 with a 0 ACU minimum auto-pauses when idle and resumes on the first connection, so idle nights and weekends cost almost nothing. |
| 45 | 12-minute boot time | A warm pool keeps pre-initialized instances stopped, so scale-out skips the long boot and I only pay for their EBS while they wait. |
| 47 | CloudFront + SSE-KMS bucket | Origin access control signs CloudFront's requests, and because the objects use SSE-KMS the key policy must also allow that distribution, not just the bucket policy. |
| 51 | Private API for overlapping CIDRs | PrivateLink (NLB + endpoint service + interface endpoints) exposes only the service and doesn't route between VPCs, so overlapping CIDRs don't matter. |
| 54 | Ransomware-proof backups | Backup Vault Lock in compliance mode means even an admin can't delete recovery points early, and the cross-account copy protects against a lost account. |
| 65 | Cap developer-created roles | A permissions boundary sets the max permissions a role can ever have, even with AdministratorAccess attached, and the developers' policy can require it on create. |

## Exam 2 - hard questions

| Q | Topic | Why the right answer is right |
| --- | --- | --- |
| 3 | S3 503 Slow Down | S3 limits are per prefix (about 3,500 PUTs/s), so spreading keys across many prefixes multiplies the write throughput. |
| 4 | Cheapest class for re-creatable data | Thumbnails can be regenerated, so One Zone-IA's single-AZ risk is fine and it still gives millisecond access for less than Standard-IA. |
| 6 | Lambda partial batch failures | With ReportBatchItemFailures the function returns only the failed message IDs, so the successful messages in the batch aren't retried. |
| 15 | KMS cost and throttling on S3 | S3 Bucket Keys make S3 use a bucket-level data key, which cuts the KMS calls a lot while still using the same customer managed key. |
| 16 | Shared NFS + SMB storage | FSx for NetApp ONTAP is the FSx option that serves the same volume over NFS and SMB, and it has dedupe, compression and snapshots built in. |
| 32 | Aurora I/O costs | When I/O is a big part of the bill (around 25% or more), Aurora I/O-Optimized drops I/O charges for a higher instance/storage price, with no app changes. |
| 59 | Multiple real-time consumers with replay | Kinesis keeps order per shard key and retains 24h for replay, and enhanced fan-out gives each consumer its own 2 MB/s per shard. |
| 65 | On-prem servers without access keys | IAM Roles Anywhere trusts the company's own CA, so servers trade their certificates for short-lived role credentials. |

## Weak domains to review before the exam

- Cost-optimized storage: picking the right S3 class or lifecycle step, and when One Zone is fine
- Encryption details: KMS key policies with CloudFront, Bucket Keys, key rotation
- Networking edge cases: GWLB, PrivateLink with overlapping CIDRs, NLB static IPs
- Smaller features I forget: warm pools, partial batch responses, Aurora I/O-Optimized, Roles Anywhere
