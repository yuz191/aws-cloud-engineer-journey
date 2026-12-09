# Week 11 - Observability, Well-Architected, and Cost

This week I brought back the Week 9 ECS Fargate service, built a CloudWatch dashboard and CPU alarm with the CLI, and load tested it until the alarm emailed me. I also checked my costs and reviewed the project against the six Well-Architected pillars.

## Files

- [well-architected-review.md](well-architected-review.md): the deliverable, with a score, one gap, and one fix for each pillar
- [dashboard.json](dashboard.json): the dashboard body (CPU, memory, and the Container Insights task count)
- [lab.sh](lab.sh): the commands I ran (`deploy`, `monitor`, `status`, `load`, `cost`, `cleanup`)
- [load.py](load.py): a small Python load generator, since I can't run `stress-ng` on a Fargate task like I did on EC2 in Week 6

## Lab 11.1 - Dashboard and alarm

```bash
bash week-11/lab.sh deploy                     # ECR image + Week 9 Terraform + Container Insights
ALERT_EMAIL=<my-email> bash week-11/lab.sh monitor
bash week-11/lab.sh status                     # alarm state, subscription, recent CPU
bash week-11/lab.sh load 720 64                # 12 minutes, 64 threads
```

The dashboard is the handbook one with two extra widgets. I added `region` to each widget because `put-dashboard` needs it, plus a line at 70% so I can see the alarm threshold on the graph.

After I confirmed the SNS email, `describe-alarms` showed `OK`. Then I ran the load test from 9:55 to 10:07 CST. It sent about 198,000 requests (about 280 per second) and 0.4% of them failed.

| Time (CST) | What happened |
| --- | --- |
| 9:54 | CPU about 0.05% |
| 9:55 | CPU 66% (load started partway through the minute) |
| 9:56 - 10:06 | CPU 91-99% |
| 10:00:55 | Alarm went from `OK` to `ALARM` and SNS sent the email |
| 10:11 | Alarm back to `OK` after the load stopped |

So the alarm fired about 4 minutes after CPU first went over 70%. It needs two 60-second periods over the threshold, and ECS metrics also arrive a little late.

![CPU graph during the load test with the 70% alarm line](screenshots/cpu-alarm.png)

Container Insights showed the same spike. The task used about 250 of its 256 CPU units, so it was completely maxed out.

![Container Insights CPU used and running task count](screenshots/container-insights.png)

I made these graphs with `aws cloudwatch get-metric-widget-image` using the same metrics as the dashboard, so I didn't have to log in to the console.

## Lab 11.2 - Cost Explorer

My AWS credits make every line in Cost Explorer show $0.00, so I filtered out credits (`RECORD_TYPE` not `Credit`) to see the real usage. `bash week-11/lab.sh cost` does the same thing. Here is December 2-8, before this lab:

| Service | Cost | Why |
| --- | --- | --- |
| EC2 - Other | $0.0166 | The 8 GB EBS snapshot I kept from Week 3 (`USE2-EBS:SnapshotUsage`). About $0.003 a day. |
| Elastic Container Service | $0.0004 | About 2 minutes of one Fargate task when I briefly brought the Week 9 stack back up on Dec 6 |
| Simple Storage Service | $0.0003 | S3 requests in `us-east-2` and `us-west-2` |

The total was about $0.02. For all of November it was $0.49, mostly the Week 6 ALB and `t3.micro` instances, the same Week 3 snapshot, and NAT Gateway hours. Trusted Advisor's "Low Utilization Amazon EC2 Instances" check needs a paid support plan (the API returned `SubscriptionRequiredException`), and I had no EC2 instances in any region I used anyway.

The lesson is that the biggest cost this week was something I forgot about, not the app. I put this in the Cost Optimization section of the review.

## Debug Lab 11.3 - "No data available"

I tested both causes the handbook lists:

- **Wrong dimension.** A widget with `ClusterName=Training-Cluster` instead of `training-cluster` showed no data at all during the load test. Metric dimensions are case-sensitive, and CloudWatch doesn't give an error, it just finds no matching metric. ([screenshot](screenshots/debug-wrong-case.png))
- **Container Insights.** I turned it on after the task was already running, and 10 minutes later there were still no `ECS/ContainerInsights` metrics or log group. Insights only collects from tasks that start after it is turned on. After `update-service --force-new-deployment`, 38 Insights metrics showed up. `lab.sh deploy` now does that redeploy for me.

One thing I noticed: the `AWS/ECS` `CPUUtilization` metric that the alarm uses had data before Insights was working. Service-level CPU and memory are basic ECS metrics, so Insights is only needed for the extra ones like task count and per-task data.

## Cleanup

```bash
bash week-11/lab.sh cleanup
```

This deletes the alarm, dashboard, SNS topic, Week 9 stack, ECR repo, and Insights log group. Like in Week 9, `terraform destroy` failed at first because WSL's DNS server couldn't resolve the AWS endpoints for Terraform, even though the AWS CLI worked. I ran it with a different DNS server just for that command:

```bash
printf 'nameserver 8.8.8.8\n' > /tmp/resolv.conf
unshare -rm bash -c 'mount --bind /tmp/resolv.conf /etc/resolv.conf && terraform -chdir=week-09 destroy -var="my_ip_cidr=<my-ip>/32"'
```

Afterwards I checked `us-east-1` with the CLI: no alarms, dashboards, SNS topics, ECR repos, VPCs, network interfaces, Elastic IPs, or log groups were left, and the cluster was `INACTIVE`.
