# AWS Cloud Engineer Journey

Week 0 environment setup and the PropertyLite starter application from the IDX Exchange AWS Cloud Engineer Intern Handbook.

The setup record is in [week-00](week-00/README.md). The reusable application stays in [propertylite](propertylite/) so later weeks can deploy the same code.

The Week 1 account setup deliverable is in [week-01](week-01/README.md).

The Week 2 IAM policy and scope explanation are in [week-02](week-02/README.md).

The Week 3 EC2 deployment, EBS snapshot, troubleshooting, and cleanup record is in [week-03](week-03/runbook.md).

The Week 4 S3, RDS, DynamoDB, data sanitization, and cleanup record is in [week-04](week-04/README.md).

The Week 5 custom VPC, bastion SSH path, NAT verification, network diagram, and cleanup record are in [week-05](week-05/README.md).

The Week 7 API Gateway, Lambda, DynamoDB, and SQS lab is in [week-07](week-07/README.md).

The Week 8 Terraform VPC configuration and command guide are in [week-08](week-08/README.md).

The Week 9 Docker image, ECS Fargate deployment, and screenshots are in [week-09](week-09/README.md).

The Week 10 GitHub Actions workflow and OIDC explanation are in [week-10](week-10/README.md).

The Week 11 CloudWatch dashboard, CPU alarm, cost check, and Well-Architected review are in [week-11](week-11/README.md).

The Week 12 capstone (one Terraform environment with blue/green deploys and an AZ failure runbook) is in [week-12](week-12/README.md).

## PropertyLite

Open Ubuntu with `wsl -d Ubuntu`, then run:

```bash
cd /mnt/d/UIUC/career/IDX_Exchange/aws-cloud-engineer-journey/propertylite
source ~/.venvs/propertylite/bin/activate
python3 app.py
```

In another terminal:

```bash
curl http://localhost:8080/health
curl http://localhost:8080/properties
curl http://localhost:8080/properties/R100234
```

The sample data is for local training. The application reads `PROPERTY_DATA_PATH` when set, otherwise `rets_property_sample.csv` in the current directory.

## Week 0 checklist

- [x] AWS personal account created and console login verified
- [x] Ubuntu WSL 2, AWS CLI, Git, VS Code extensions, and Terraform verified
- [x] GitHub repository created and this project pushed
- [x] All three PropertyLite endpoints return JSON

Ubuntu is installed in `D:\Program Files\Ubuntu` and opens as user `yuz191`. The account owner set its password privately, so `sudo` is available when needed.

Do not commit AWS credentials, access keys, or personal account recovery information.
