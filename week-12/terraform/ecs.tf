resource "aws_ecr_repository" "app" {
  name                 = "property-api"
  image_tag_mutability = "MUTABLE"
  force_delete         = true # so terraform destroy also removes the images

  image_scanning_configuration {
    scan_on_push = true
  }
}

# Week 11 found that Container Insights has to be on before tasks start.
resource "aws_ecs_cluster" "main" {
  name = "${local.name}-cluster"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/${local.name}"
  retention_in_days = 7
}

# Tasks only accept traffic from the ALB.
resource "aws_security_group" "tasks" {
  name        = "${local.name}-tasks-sg"
  description = "Port 8080 from the ALB only"
  vpc_id      = module.vpc.vpc_id

  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_ecs_task_definition" "app" {
  for_each = local.colors

  family                   = "${local.name}-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  container_definitions = jsonencode([{
    name         = "property-api"
    image        = "${aws_ecr_repository.app.repository_url}:latest"
    essential    = true
    portMappings = [{ containerPort = 8080 }]

    environment = [
      { name = "PROPERTY_TABLE", value = aws_dynamodb_table.properties.name },
      { name = "AWS_DEFAULT_REGION", value = var.region },
      { name = "DEPLOY_COLOR", value = each.key },
    ]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.app.name
        "awslogs-region"        = var.region
        "awslogs-stream-prefix" = each.key
      }
    }
  }])
}

# Two services, one per color. Blue starts live and green starts empty. After
# that, deploy.sh decides which one runs and gets traffic, so Terraform ignores
# the task definition and count it would otherwise reset.
resource "aws_ecs_service" "app" {
  for_each = local.colors

  name            = "${local.name}-${each.key}"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.app[each.key].arn
  desired_count   = each.key == "blue" ? var.desired_count : 0
  launch_type     = "FARGATE"

  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200
  health_check_grace_period_seconds  = 30

  # After the AZ drill, ECS left both tasks in us-east-1b. I turned this on,
  # but it still hadn't moved one back after 10 minutes, so the runbook uses
  # --force-new-deployment to spread them again.
  availability_zone_rebalancing = "ENABLED"

  network_configuration {
    subnets         = module.vpc.private_subnets
    security_groups = [aws_security_group.tasks.id]
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.app[each.key].arn
    container_name   = "property-api"
    container_port   = 8080
  }

  lifecycle {
    ignore_changes = [task_definition, desired_count]
  }

  depends_on = [aws_lb_listener_rule.color, aws_iam_role_policy_attachment.execution]
}
