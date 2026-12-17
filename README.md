# AWS Cloud Engineer Journey

My work for the IDX Exchange AWS Cloud Engineer Intern program. I went through all 12 weeks, from account setup to a capstone that deploys the whole PropertyLite stack with Terraform and GitHub Actions. Every week's resources were torn down after the lab.

## Weeks

| Week | Topic | Deliverable |
| --- | --- | --- |
| 0 | Environment setup and PropertyLite app | [week-00](week-00/README.md) |
| 1 | Account setup, MFA, billing alerts | [week-01](week-01/README.md) |
| 2 | IAM policies and scoping | [week-02](week-02/README.md) |
| 3 | EC2 deploy, EBS snapshot, troubleshooting | [week-03](week-03/runbook.md) |
| 4 | S3, RDS, DynamoDB | [week-04](week-04/README.md) |
| 5 | Custom VPC, bastion, NAT | [week-05](week-05/README.md) |
| 6 | ALB + Auto Scaling load test | [week-06](week-06/load-test-report.md) |
| 7 | API Gateway, Lambda, SQS | [week-07](week-07/README.md) |
| 8 | Terraform VPC | [week-08](week-08/README.md) |
| 9 | Docker and ECS Fargate | [week-09](week-09/README.md) |
| 10 | GitHub Actions with OIDC | [week-10](week-10/README.md) |
| 11 | CloudWatch, cost check, Well-Architected review | [week-11](week-11/README.md) |
| 12 | Capstone: blue/green deploys, AZ failure drill, walkthrough video, practice exams | [week-12](week-12/README.md) |

## Run PropertyLite locally

The app lives in [propertylite](propertylite/) and is reused by the later weeks. In WSL:

```bash
cd propertylite
source ~/.venvs/propertylite/bin/activate
python3 app.py
curl http://localhost:8080/health
```

It reads `PROPERTY_DATA_PATH` if set, otherwise `rets_property_sample.csv`. The sample data is for training only.

## Status

All 12 weeks are done. The capstone environment is torn down, and the `DEPLOY_ENABLED` repo variable is back to `false`, so a push doesn't try to deploy. SAA-C03 practice scores: 52/65 and 57/65.

No AWS credentials or keys are committed to this repo.
