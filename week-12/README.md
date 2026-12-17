# Week 12 - Capstone: PropertyLite in Production

This week I put everything from Weeks 1-11 into one Terraform environment: the VPC with NAT, PropertyLite on ECS Fargate behind an ALB, the DynamoDB `Properties` table, the GitHub Actions pipeline, and the CloudWatch dashboard and alarms. The only app change is that `load_properties()` now reads DynamoDB instead of the CSV.

For the two depth items I picked **blue/green deployment** and the **AZ failure runbook**.

## Files

- [architecture.md](architecture.md): the one-page plan and final diagram
- [terraform/](terraform/): everything in AWS (network, ALB, ECS, DynamoDB, IAM, monitoring)
- [deploy.sh](deploy.sh): the blue/green deploy and rollback
- [../.github/workflows/deploy.yml](../.github/workflows/deploy.yml): the pipeline, now at the repo root so it actually runs
- [capstone.sh](capstone.sh): `up`, `drill`, `graphs`, `cost`, `down`
- [probe.py](probe.py): calls the ALB 4 times a second and logs failures during the drill
- [blue-green.md](blue-green.md) and [dr-runbook.md](dr-runbook.md): the two depth item write-ups
- [practice-exams.md](practice-exams.md): SAA-C03 practice exam log

## What changed in the app

[app.py](../propertylite/app.py) reads DynamoDB when `PROPERTY_TABLE` is set (it is in the task definition). Listing by ID is a `GetItem`, and the list is a scan, which is fine for a small table. Without `PROPERTY_TABLE` it still reads the CSV, so I can run it locally like in Week 0.

`/health` now also returns the version (the commit SHA) and the color, so I can see which build is live. It also does a small DynamoDB read, so a task that can't reach the table is marked unhealthy and never gets traffic.

## Setup

Run from WSL at the repo root. Docker Desktop has to be running.

```bash
bash week-12/capstone.sh up
```

This applies Terraform for the ECR repo, pushes a first image, then applies everything else. Terraform also seeds the table from the sample CSV. At the end it prints the ALB URL and target health. To get alarm emails, add `alert_email = "..."` to `week-12/terraform/terraform.tfvars` (git ignores it).

If the GitHub OIDC provider from Week 10 still exists, Terraform can't create another one. Either delete it first, or pass its ARN with `github_oidc_provider_arn`.

To turn on the pipeline, set two repo variables in GitHub (Settings > Secrets and variables > Actions > Variables):

- `AWS_ACCOUNT_ID`: my account ID
- `DEPLOY_ENABLED`: `true` while the environment is up. I set it to `false` before teardown, so a push doesn't fail against an environment that isn't there.

After that, a push to `main` that changes `propertylite/` is the only way new code gets to the ALB.

## Teardown

```bash
bash week-12/capstone.sh down
```

Everything was created by Terraform, so `terraform destroy` removes all of it, including the ECR images. Like in Weeks 9 and 11, if Terraform can't resolve AWS endpoints from WSL, run it with a different DNS server:

```bash
printf 'nameserver 8.8.8.8\n' > /tmp/resolv.conf
unshare -rm bash -c 'mount --bind /tmp/resolv.conf /etc/resolv.conf && bash week-12/capstone.sh down'
```

When I tore it down, `terraform destroy` removed all 49 resources in about 4 minutes. Most of that was the internet gateway, which waits for the NAT Gateway and ALB network interfaces to go away. Three things were left that Terraform doesn't manage, so I removed them by hand:

- The Container Insights log group `/aws/ecs/containerinsights/propertylite-cluster/performance`. It came back once after I deleted it, probably because the last metrics arrived late. The second delete stayed gone.
- Task definitions `propertylite-green:2-4`, which `deploy.sh` had registered. They're free, but I deregistered them anyway.
- The `DEPLOY_ENABLED` repo variable goes back to `false`, so a push can't try to deploy to an environment that's gone.

Then I checked with the CLI. The cluster was `INACTIVE`, and there were no Week 12 VPCs, NAT Gateways, Elastic IPs, load balancers, network interfaces, DynamoDB tables, ECR repos, alarms, dashboards, SNS topics, IAM roles, or log groups left.

## Cost

While it is up, the main costs are the NAT Gateway (about $0.045/hour), the ALB (about $0.023/hour), and two 0.25 vCPU Fargate tasks (about $0.025/hour together). That is roughly $0.10/hour, so I only keep it up while I'm working on it. DynamoDB on-demand is close to $0 for this traffic.

## Results

**Build from nothing.** `capstone.sh up` created 48 resources in about 7 minutes (10:16 to 10:23). Most of that time was the ALB (2 min 22 s) and the NAT Gateway (1 min 34 s). It ended with two healthy blue tasks, one in each AZ. Running `terraform plan` right after said there were no changes.

The first run failed right away because Terraform couldn't resolve `sts.us-east-1.amazonaws.com` from WSL. This is the same DNS problem as Weeks 9 and 11, so I ran it with the `unshare` fix from the Teardown section.

**The app reads DynamoDB.** All endpoints worked through the ALB, and `/properties/NOPE` returned 404. To make sure the data wasn't coming from the CSV that's still in the image, I added an item `R999999` to the table with the CLI. The API returned it right away, and after I deleted it, the API returned 404.

**Deploys and the AZ drill.** See [blue-green.md](blue-green.md) and [dr-runbook.md](dr-runbook.md). In short, a bad image was stopped before users saw it, and a good deploy and a rollback both had 0 failed requests. Losing one AZ caused about 30 seconds of errors for some requests.

**Pipeline.** The first push failed at the OIDC step, because GitHub's token now has the repo IDs in its `sub` claim. After I fixed the trust policy, the re-run deployed commit `1d119b8` to green in about 4 minutes with no failed requests. The details are in [blue-green.md](blue-green.md).

**Monitoring.** I made these graphs with `capstone.sh graphs`, from the same metrics as the dashboard. Both alarms stayed `OK` the whole time. CPU never got above about 7%, and the 5xx alarm didn't catch the AZ drill (explained in the runbook).

![ECS CPU for both colors](screenshots/cpu.png)
![Running tasks per color](screenshots/tasks.png)
![ALB requests and 5xx](screenshots/alb-requests.png)

**Cost.** For the last 7 days (credits left out), `capstone.sh cost` showed about $0.14. $0.10 of that was Cost Explorer itself, because every `get-cost-and-usage` call costs $0.01. Then $0.017 for EC2-Other (mostly my old Week 3 snapshot), $0.012 for ECS, and $0.005 for VPC. Cost Explorer is about a day behind, so most of this session's ALB and NAT time isn't in there yet.

## Walkthrough

Video link: https://drive.google.com/file/d/1gQpCMIyOsuFL76zATuqJ3gqzdi9ipOJS/view?usp=sharing

## Practice exams

See [practice-exams.md](practice-exams.md).
