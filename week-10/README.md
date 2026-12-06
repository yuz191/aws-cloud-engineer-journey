# Week 10 - CI/CD with GitHub Actions and OIDC

This week I set up a GitHub Actions workflow that ships PropertyLite to the Week 9 ECS Fargate service. A push to `main` that changes `propertylite/` builds a new image, pushes it to ECR, and makes ECS run it.

## Files

- [.github/workflows/deploy.yml](.github/workflows/deploy.yml): the workflow
- [trust-policy.json](trust-policy.json): the trust policy for `github-actions-deploy-role`, with my account ID removed

GitHub only runs workflows from `.github/workflows/` at the repo root, so the workflow also needs a copy there to run. The one in this folder is the deliverable.

## How it works

1. GitHub gives the job a short-lived OIDC token that says which repo and branch it is running for.
2. `configure-aws-credentials` sends that token to AWS STS and asks to assume `github-actions-deploy-role`.
3. STS checks the token against the role's trust policy. If it matches, the job gets temporary credentials that last about an hour.
4. The job builds the image from `propertylite/`, tags it with `latest` and the commit SHA, and pushes both tags to ECR.
5. `aws ecs update-service --force-new-deployment` starts new tasks that pull the new `latest` image. The job waits until the service is stable, so a bad deploy shows up as a failed run.

A few changes from the handbook version:

- `permissions: id-token: write` is inside the job. This is the cause of Debug Lab 10.2: if it is only set somewhere else, GitHub doesn't create the token and the AWS step fails.
- The trust policy only allows the `main` branch of my repo, not `repo:*` or every branch.
- The account ID comes from a repo variable (`AWS_ACCOUNT_ID`), so it isn't in the code. It isn't a secret, it just keeps the repo clean.
- The workflow only runs when `propertylite/` or the workflow changes, so a README edit doesn't redeploy anything.

To prove the pipeline ships new code and doesn't just restart the old image, the lab changes `/health` in [app.py](../propertylite/app.py) to return `"version": "1.1"` and pushes it.

## Why OIDC is safer than access keys in GitHub secrets

With access keys, I would create an IAM user and paste its key ID and secret into GitHub. Those keys never expire on their own. If they leak through a log, a fork, a compromised action, or GitHub itself, anyone can use them from anywhere until I notice and rotate them. I would also have to remember to rotate them myself.

With OIDC, nothing long-lived is stored in GitHub. Each run gets a token that is only valid for a few minutes, and AWS trades it for credentials that expire in about an hour. The trust policy also checks where the token came from, so only my repo's `main` branch can assume the role. A token from another repo, a fork, or a different branch is rejected. CloudTrail also shows the role session for each run, which makes it easier to trace what the pipeline did.

The role still needs tight permissions. For this lab it has `AmazonECS_FullAccess` and `AmazonEC2ContainerRegistryPowerUser`, which is more than the workflow needs. In a real project I would limit it to pushing to one ECR repo and updating one ECS service.

## Setup

1. IAM > Identity providers > Add provider > OpenID Connect, URL `https://token.actions.githubusercontent.com`, audience `sts.amazonaws.com`.
2. Create `github-actions-deploy-role` with [trust-policy.json](trust-policy.json) and attach the two policies above.
3. In GitHub, add a repo variable `AWS_ACCOUNT_ID` under Settings > Secrets and variables > Actions > Variables.
4. Deploy the Week 9 ECR repo and ECS service again, then push a change to `propertylite/` on `main`.
5. Check that the run is green, ECS shows a new deployment, and `curl http://<task-ip>:8080/health` returns `"version": "1.1"`.

## Cleanup

Tear down the Week 9 stack with `terraform destroy`, delete the ECR repo, then delete `github-actions-deploy-role` and the GitHub OIDC provider in IAM.
