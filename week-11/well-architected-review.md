# Week 11 - Well-Architected Review

This review scores PropertyLite as it stands after Week 10, which is the starting point for my capstone:

- The Week 9 ECS Fargate service (`property-api-service` on `training-cluster`, `us-east-1`), with one 0.25 vCPU / 512 MB task in a public subnet and a public IP. A security group only lets my IP reach port 8080.
- The image is built from [propertylite/](../propertylite/) and reads the sample CSV baked into it.
- The Week 10 GitHub Actions workflow deploys with OIDC instead of access keys.
- The Week 11 dashboard and CPU alarm.

The VPC, ECS service, and IAM role are in Terraform. The ECR repo, OIDC role, dashboard, and alarm were made with the CLI or the console.

I scored each pillar from 1 (missing) to 5 (production ready).

| Pillar | Score |
| --- | --- |
| Operational Excellence | 3 |
| Security | 2 |
| Reliability | 1 |
| Performance Efficiency | 2 |
| Cost Optimization | 4 |
| Sustainability | 3 |

## Operational Excellence - 3/5

What works: the network and ECS service are in Terraform, a push to `main` deploys new code, and logs go to CloudWatch.

**Gap:** Not everything is code. The ECR repo, deploy role, dashboard, and alarm were made by hand or with one-off CLI commands, and the Terraform state is a local file on my laptop. If my laptop is lost, nobody else can run `terraform plan` safely.

**Fix:** Move the ECR repo, OIDC role, dashboard, SNS topic, and alarm into Terraform (`aws_cloudwatch_dashboard`, `aws_cloudwatch_metric_alarm`, and so on), and store the state in an S3 backend with a DynamoDB lock table.

## Security - 2/5

What works: GitHub uses OIDC instead of stored keys, the trust policy only allows my repo's `main` branch, and the security group is limited to my IP.

**Gap:** The task runs in a public subnet with its own public IP and serves plain HTTP on port 8080. The deploy role also has `AmazonECS_FullAccess` and `AmazonEC2ContainerRegistryPowerUser`, which is far more than it needs.

**Fix:** Put the task in a private subnet behind an ALB with an HTTPS listener (ACM certificate), and only let the ALB's security group reach the task. Replace the two managed policies with one policy that can push to the `property-api` repo and update `property-api-service` only.

## Reliability - 1/5

What works: the ECS service restarts the task if it stops, and the Week 10 workflow waits for `services-stable`, so a bad deploy fails the run.

**Gap:** There is only one task, so any restart or deploy is downtime. The task definition has no health check, so ECS only replaces the task when the process exits, not when it stops answering. Deploys also use the `latest` tag, so I can't easily roll back to a known good image.

**Fix:** Run at least two tasks across `us-east-1a` and `us-east-1b` behind an ALB that checks `/health`, and turn on the ECS deployment circuit breaker with rollback. Have the workflow deploy the image by commit SHA so rolling back means redeploying the previous SHA.

## Performance Efficiency - 2/5

What works: Fargate lets me change CPU and memory with one line in the task definition.

**Gap:** The app uses Flask's built-in development server and reads the whole CSV file again on every request. In the Lab 11.1 load test, about 280 requests per second from my laptop pushed the 0.25 vCPU task to 93-99% CPU, and some requests started to fail. There is no auto scaling, so one task has to handle everything.

**Fix:** Run the app with Gunicorn and a few workers, load the data once at startup (or query DynamoDB/RDS in the capstone), and add ECS service auto scaling with target tracking on CPU at 50-60%, the same idea as the Week 6 Auto Scaling group.

## Cost Optimization - 4/5

What works: Cost Explorer showed my real usage for December 2-8 was about $0.02 before credits. I picked Fargate with the smallest size, kept the task in a public subnet so I don't pay for a NAT Gateway, set log retention to 1 day, and destroy the stack after each lab.

**Gap:** The top cost this week was not even the app. It was an 8 GB EBS snapshot from Week 3 that I kept and forgot about. It costs about $0.003 a day, and that was 95% of my spend this week. I also have no cost tags, so Cost Explorer can't tell me which week or project a cost belongs to.

**Fix:** Delete the old snapshot (or add a Data Lifecycle Manager rule so snapshots expire), and add a `Project` tag to every resource through Terraform `default_tags`, then turn it on as a cost allocation tag. My AWS Budget from Week 1 can stay as the backstop.

## Sustainability - 3/5

What works: the task is small and the stack is destroyed when I'm not using it, so almost nothing runs idle.

**Gap:** The image is `python:3.12-slim` built for x86, and when the capstone is up it will run 24/7 even though nobody uses it at night.

**Fix:** Build the image for ARM64 and set `runtime_platform { cpu_architecture = "ARM64" }` so it runs on Graviton, which uses less energy and costs about 20% less. For a training environment, schedule the service to scale to zero tasks outside working hours.

## What I'll do first in Week 12

1. Reliability: two tasks behind an ALB with a `/health` check, and deploy by commit SHA.
2. Security: move the tasks to private subnets and tighten the deploy role.
3. Operational Excellence: get the dashboard, alarm, and ECR repo into Terraform with remote state.
