# PropertyLite Final Architecture

I wrote this before building anything for Week 12. The goal is not new features. It is to take the pieces from Weeks 1-11 and turn them into one environment that Terraform can build and destroy.

## What I'm keeping, replacing, or dropping

| Week | What I built | In the capstone |
| --- | --- | --- |
| 1-2 | Account, MFA, budget, IAM users and policies | Kept. I run Terraform as my admin user. |
| 3 | PropertyLite on one EC2 instance | Replaced by ECS Fargate |
| 4 | S3 lifecycle, RDS MySQL, DynamoDB `Properties` | DynamoDB kept as the data store. No RDS (see below). |
| 5 | VPC with public/private subnets, NAT, bastion | Kept the VPC and NAT. No bastion, since nothing needs SSH now. |
| 6 | ALB + Auto Scaling Group of EC2 | ALB kept, now in front of ECS tasks. The ASG is gone. |
| 7 | API Gateway + Lambda + SQS | Not used. The container serves the API. |
| 8 | Terraform VPC module | Kept, same module and version |
| 9 | Docker image, ECR, ECS Fargate in a public subnet | Kept, but the tasks moved to private subnets |
| 10 | GitHub Actions with OIDC | Kept and changed to do blue/green deploys |
| 11 | CloudWatch dashboard, CPU alarm, SNS | Kept, moved into Terraform, plus a 5xx alarm |

I picked DynamoDB over RDS because the app only does two kinds of reads: one listing by ID, and all listings. That fits a key-value table. It is also much cheaper to leave idle than an RDS instance, and there is no database password to manage.

## Final state

```mermaid
flowchart LR
  user([Users]) -->|HTTP 80| alb

  subgraph vpc["VPC 10.2.0.0/16 (us-east-1)"]
    subgraph pub["Public subnets (1a, 1b)"]
      alb[Application Load Balancer]
      nat[NAT Gateway<br/>1a only]
    end
    subgraph priv["Private subnets (1a, 1b)"]
      blue[ECS service<br/>propertylite-blue]
      green[ECS service<br/>propertylite-green]
    end
    ep[DynamoDB gateway endpoint]
  end

  alb -->|live listener| blue
  alb -.->|after cutover| green
  blue --> ep
  green --> ep
  ep --> ddb[(DynamoDB<br/>Properties)]
  blue -->|image pull, logs| nat
  green --> nat
  nat --> ecr[ECR property-api]
  nat --> cw[CloudWatch Logs]

  gh[GitHub Actions<br/>push to main] -->|OIDC role| ecr
  gh -->|deploy.sh| alb
  cw --> dash[Dashboard + alarms] --> sns[SNS email]
```

- **Network**: two AZs. The ALB and the NAT Gateway are in public subnets. The tasks are in private subnets and only accept port 8080 from the ALB's security group.
- **Compute**: two ECS services, blue and green, each with its own target group. Only one gets traffic. Each runs 2 tasks (one per AZ) when live and 0 when idle.
- **Data**: the `Properties` DynamoDB table, seeded from the sample CSV by Terraform. The app reads it through a free gateway endpoint. Point-in-time recovery is on.
- **Delivery**: a push to `main` that changes `propertylite/` builds the image, starts it on the idle color, tests it, and only then moves the listener.
- **Observability**: the dashboard shows both colors, and two alarms (CPU and 5xx) email me through SNS.

## Things I know are weak

- One NAT Gateway. If us-east-1a goes down, tasks in 1b keep serving but new tasks can't pull images. The DR runbook covers this.
- HTTP only. A real site would need a domain and an ACM certificate for HTTPS on the ALB.
- Terraform state is local. A team would put it in S3 with a lock.
