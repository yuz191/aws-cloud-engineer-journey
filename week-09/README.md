# Week 9 - Docker and ECS Fargate

On December 1, 2026, I put PropertyLite in a Docker container and ran it on ECS Fargate in `us-east-1`. I didn't change `app.py`, and the image only uses the small sample CSV.

## Files

- [Dockerfile](Dockerfile): a copy of [propertylite/Dockerfile](../propertylite/Dockerfile), which is the one I built from
- [task-definition.json](task-definition.json): the task definition from AWS, with my account ID removed
- [main.tf](main.tf): the VPC, security group, IAM role, log group, and ECS resources

## How it works

Docker builds the image in layers. The Dockerfile installs the requirements before copying the app, so Docker can reuse that layer when only the app code changes. ECR stores the image, the task definition says how to run it, and the ECS service keeps one copy running.

I used Fargate because there are no EC2 instances to manage. With the EC2 launch type, I would have more control over the servers, but I would also need to patch and scale them.

I made two additions to the handbook's Terraform:

- A security group that allows port 8080 only from my IP. The VPC's default security group would block my `curl` request.
- A CloudWatch log group, so I can read the container logs.

I also turned off the NAT Gateway from Week 8. The task is in a public subnet with a public IP, so it doesn't need one.

## Steps

Run these from the repo root. Replace `<account-id>` and `<my-ip>` with your own values.

```bash
cd propertylite
aws ecr create-repository --repository-name property-api --region us-east-1
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin <account-id>.dkr.ecr.us-east-1.amazonaws.com
docker build -t property-api .
docker tag property-api:latest <account-id>.dkr.ecr.us-east-1.amazonaws.com/property-api:latest
docker push <account-id>.dkr.ecr.us-east-1.amazonaws.com/property-api:latest

cd ../week-09
terraform init
terraform plan -var="my_ip_cidr=<my-ip>/32"
terraform apply -var="my_ip_cidr=<my-ip>/32"
```

## Results

The service had one running task:

![Terminal output showing one running Fargate task](screenshots/running-task.png)

The health check returned `{"status":"ok"}`, and the listing request also worked:

![Terminal output showing the health check and listing responses](screenshots/curl-response.png)

## Debug lab: task won't start

To see this error myself, I removed `AmazonECSTaskExecutionRolePolicy` from the task execution role and started a new deployment. About 40 seconds later, I found a new task that had failed with `TaskFailedToStart`. The stopped reason said the role was not authorized to perform `ecr:GetAuthorizationToken`, so ECS couldn't log in to ECR to pull the image. The container never started, so for this error the stopped reason was the place to look, not the app logs.

`terraform plan` showed that the policy attachment was missing, and `terraform apply` added it back. After another deployment, a new task started and `/health` returned HTTP 200.

## Cleanup

I used `terraform destroy` for the ECS resources and VPC, then deleted the ECR repository:

```bash
terraform destroy -var="my_ip_cidr=<my-ip>/32"
aws ecr delete-repository --repository-name property-api --region us-east-1 --force
```

The first destroy stopped partway because Terraform couldn't look up the AWS addresses from WSL. I used a different DNS server for that command, and it removed the rest. I then checked with the AWS CLI. The cluster was `INACTIVE` with no running tasks, and there was no lab VPC, network interface, NAT Gateway, Elastic IP, log group, IAM role, or ECR repository left.
