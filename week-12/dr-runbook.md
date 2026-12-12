# Depth item 2 - AZ failure runbook

**Service:** PropertyLite on ECS Fargate behind an ALB, 2 tasks across us-east-1a and us-east-1b, data in DynamoDB.

## What happens when one AZ fails

| Part | What happens | Data lost |
| --- | --- | --- |
| ALB | It has a node in each AZ. Health checks fail for targets in the bad AZ, and after 2 failed checks (about 20 s) it stops sending them traffic. | None |
| ECS tasks | The task in the bad AZ is marked unhealthy and replaced. ECS may try to put the new task in the bad AZ again, so I move the service to the good subnet. | None, the app keeps no state |
| DynamoDB | Regional. AWS stores it in 3 AZs, so one AZ going down doesn't affect it. | None |
| NAT Gateway | There is only one, in 1a. If 1a fails, tasks in 1b keep serving, but new tasks can't pull images from ECR. | None |

**Targets:** RTO under 5 minutes for full capacity. RPO is 0 for an AZ failure. For a bad write or deleted data, point-in-time recovery on the table can restore to any second in the last 35 days.

## Detect

- The "Healthy Targets by Color" graph drops from 2 to 1.
- Don't count on the `propertylite-5xx` alarm. In the drill, users got timeouts, not 5xx responses, so it stayed `OK` (see below).
- `bash week-12/deploy.sh status` shows which AZ each target is in and its health.
- The AWS Health Dashboard says if AWS itself has an AZ problem.

## Recover

1. Check that users are still getting answers: `curl http://<alb-dns>/health`. If it works, the ALB has already moved traffic to the healthy AZ.
2. Move the live service to the healthy AZ's private subnet only:
   ```bash
   aws ecs update-service --cluster propertylite-cluster --service propertylite-<live-color> \
     --network-configuration "awsvpcConfiguration={subnets=[<healthy-private-subnet>],securityGroups=[<tasks-sg>],assignPublicIp=DISABLED}"
   ```
3. Wait for 2 healthy targets, both in the good AZ: `bash week-12/deploy.sh status`.
4. If the failed AZ is 1a, the NAT Gateway is gone too. Don't deploy until it's back, because new tasks can't pull the image. Tasks that are already running are fine.
5. When the AZ is back, add both subnets again with `--force-new-deployment`, and check there is one task per AZ. Without the redeploy, ECS keeps both tasks in the good AZ.

## Drill

`bash week-12/capstone.sh drill` puts a deny-all network ACL on the 1a private subnet, which is as close to an AZ outage as I can get from my account. A probe calls the ALB 4 times a second the whole time and logs every failed request. The script follows the steps above, then puts everything back.

## Measured results

Before the drill, blue had one task in 1a and one in 1b.

| Time (CST) | T+ | What happened |
| --- | --- | --- |
| 10:35:56 | 0 s | Deny-all ACL on the 1a private subnet. First failed request. |
| 10:36:23 | 27 s | Last failed request. The ALB marked the 1a target unhealthy at T+28 s. |
| 10:36:25 | 30 s | Service moved to the 1b subnet only |
| 10:40:16 | 261 s | 2 healthy tasks, both in 1b |
| 10:40:21 | | ACL and both subnets restored |

Out of 1,042 probe requests, 9 failed, all in that first 27 seconds. Each one was a 3-second timeout, so the probe spent most of that window waiting. Requests that went to the 1a task just hung until the ALB stopped sending traffic there. There was no quick error that a client could retry.

**Measured RTO:**
- For users, about 30 seconds. That is 2 failed health checks 10 seconds apart, plus the time for the check to time out.
- For full capacity (2 tasks again), 4 min 21 s.

**Measured RPO:** 0. The table still had all 3 items after the drill. It is a regional service, and the app doesn't keep anything in the tasks.

## Things the drill found

- **The 5xx alarm missed it.** Both alarms stayed `OK`, because the failed requests timed out instead of getting a 5xx. Only the dashboard showed the problem. Next I would add an alarm for healthy targets below 2, or for high `TargetResponseTime`.
- **ECS doesn't move tasks back on its own.** After I restored both subnets, both tasks stayed in 1b. I turned on `availability_zone_rebalancing` in Terraform and watched for 10 minutes, and nothing moved. A `--force-new-deployment` got one task back into 1a in 3 min 20 s, so that is now in the runbook and in the drill script.

## What I would change

- One NAT Gateway per AZ (about $32/month more each), or VPC endpoints for ECR and CloudWatch Logs, so 1b doesn't depend on 1a.
- An ECS capacity provider strategy or a service that spans 3 AZs, so losing one AZ only removes a third of the capacity.
