terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0, < 6.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project = "propertylite"
      Week    = "12"
    }
  }
}

data "aws_caller_identity" "current" {}

locals {
  name    = "propertylite"
  account = data.aws_caller_identity.current.account_id
  colors  = toset(["blue", "green"])
}

# Week 5 network, now in Terraform like Week 8: public subnets for the ALB and
# NAT Gateway, private subnets for the tasks. One NAT Gateway keeps cost down.
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "5.8.1"

  name = "${local.name}-vpc"
  cidr = "10.2.0.0/16"

  azs             = ["${var.region}a", "${var.region}b"]
  public_subnets  = ["10.2.1.0/24", "10.2.2.0/24"]
  private_subnets = ["10.2.101.0/24", "10.2.102.0/24"]

  enable_dns_hostnames = true
  enable_nat_gateway   = true
  single_nat_gateway   = true
}

# DynamoDB traffic stays inside AWS instead of going through the NAT Gateway.
# Gateway endpoints are free.
resource "aws_vpc_endpoint" "dynamodb" {
  vpc_id            = module.vpc.vpc_id
  service_name      = "com.amazonaws.${var.region}.dynamodb"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = module.vpc.private_route_table_ids
}
