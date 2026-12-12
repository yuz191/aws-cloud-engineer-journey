# Depth item 1 - Blue/green deployment

## How it works

There are two ECS services, `propertylite-blue` and `propertylite-green`, and each has its own target group. The ALB's port 80 listener forwards to one of them, which is the live color. The other one has 0 tasks.

The listener also has two header rules. A request with `X-Deploy-Color: green` always goes to green, even when green isn't live. This lets me (or the pipeline) test the new version through the real ALB before any user sees it.

[deploy.sh](deploy.sh) does the cutover. GitHub Actions runs it after pushing the image:

1. Read the listener to find the live color. The other one is idle.
2. Copy the idle service's task definition, change only the image, and register it.
3. Scale the idle service to 2 tasks and wait until ECS says it is stable.
4. Wait until its target group has exactly 2 healthy targets. `/health` also reads DynamoDB, so a task without table access won't pass.
5. Smoke test through the ALB with the test header: `/health` must return the idle color and `/properties/R100234` must return 200.
6. Only then change the listener's default action to the idle target group.
7. Wait 20 seconds for old requests to finish, then scale the old color to 0.

If any check in steps 3-5 fails, the script scales the new color back to 0 and exits with an error, so the GitHub run turns red. Users never left the old color, so there is nothing else to undo.

## Rollback after a cutover

If a problem shows up after the cutover (the 5xx alarm fires, for example):

```bash
bash week-12/deploy.sh rollback
```

This starts the previous color again with its last task definition, runs the same checks, and moves the listener back. The old task definition is still on that service, so nothing has to be rebuilt. It takes as long as starting new tasks, a couple of minutes. Keeping the old color running for a while after a cutover would make rollback instant, but it doubles the Fargate cost.

## Why Terraform ignores some fields

Terraform sets up blue as live with the first task definition. After that, `deploy.sh` changes the listener, the task definitions, and the counts. I added `ignore_changes` for those fields, so a later `terraform apply` doesn't undo a deploy or send traffic back to blue.

## Results

I tested this by running `deploy.sh` from WSL with two images I pushed myself. While it ran, [probe.py](probe.py) called the ALB 4 times a second.

**Bad deploy.** I built an image where `/properties/<id>` always throws an error, but `/health` still works. This is the kind of bug a health check alone wouldn't catch.

| Time (CST) | What happened |
| --- | --- |
| 10:27:20 | Live is blue, new image goes to green |
| 10:30:35 | Both green targets healthy |
| 10:30:36 | Smoke test got HTTP 500 from `/properties/R100234`, green scaled back to 0 |

The script exited with code 1 and `/health` on the live URL still said `"color":"blue"`.

**Good deploy** (image `v2`):

| Time (CST) | What happened |
| --- | --- |
| 10:30:42 | Live is blue, `v2` goes to green |
| 10:32:57 | Both green targets healthy |
| 10:32:58 | Smoke test passed |
| 10:33:04 | Listener switched to green |
| 10:33:26 | Blue scaled to 0, done |

So a deploy takes a bit under 3 minutes, and almost all of that is starting the new tasks. The probe sent 1,524 requests during both deploys and **none of them failed**.

**Rollback.** Right after, I ran `deploy.sh rollback`. Blue started again at 10:34:08, the listener moved back at 10:35:01, and it finished at 10:35:21. That is under a minute to get traffic back, and the probe saw 0 failures out of 306 requests.

![Healthy targets per color during the deploys and the AZ drill](screenshots/healthy-targets.png)

## Through the real pipeline

Then I pushed the Week 12 commits to `main`. The [first run](https://github.com/yuz191/aws-cloud-engineer-journey/actions/runs/49027504609) failed at the OIDC step with `Not authorized to perform sts:AssumeRoleWithWebIdentity`, and nothing got built. CloudTrail showed the token's subject:

```
repo:yuz191@71933048/aws-cloud-engineer-journey@1384130104:ref:refs/heads/main
```

GitHub now puts the owner and repo IDs in the `sub` claim for my repo. My trust policy only had `repo:yuz191/aws-cloud-engineer-journey:ref:refs/heads/main`, which is the format from Week 10, so AWS said no. I added the new format to the trust policy in [iam.tf](terraform/iam.tf), still as an exact match with no wildcard, and re-ran the job.

Attempt 2 passed in about 4 minutes:

| Time (CST) | Step |
| --- | --- |
| 15:47:42 | OIDC role assumed (1 s) |
| 15:47:44 | Image built and pushed (8 s, the layers were cached) |
| 15:47:52 | `deploy.sh` started, blue live, new image to green |
| 15:51:42 | Done, green live |

After that, `/health` on the ALB returned `{"color":"green","status":"ok","version":"1d119b8"}`. That is the commit SHA, so the code that's live is the code I pushed. The probe sent 1,084 requests during the run and **none of them failed**.
