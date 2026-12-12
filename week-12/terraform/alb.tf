# Week 6 pattern, but the targets are Fargate task IPs instead of EC2 instances.
resource "aws_security_group" "alb" {
  name        = "${local.name}-alb-sg"
  description = "HTTP from the internet to the ALB"
  vpc_id      = module.vpc.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_lb" "main" {
  name               = "${local.name}-alb"
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = module.vpc.public_subnets
}

# One target group per color for blue/green.
resource "aws_lb_target_group" "app" {
  for_each = local.colors

  name        = "${local.name}-${each.key}"
  port        = 8080
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = module.vpc.vpc_id

  # Default is 300 seconds, which makes every cutover and drill slow.
  deregistration_delay = 15

  health_check {
    path                = "/health"
    interval            = 10
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app["blue"].arn
  }

  # The deploy script moves the listener between blue and green, so Terraform
  # only sets the first target group and then leaves it alone.
  lifecycle {
    ignore_changes = [default_action]
  }
}

# A request with "X-Deploy-Color: green" always goes to green (same for blue).
# This lets the deploy script test the new color before real traffic moves.
# ECS also needs every target group attached to the ALB, even the idle one.
resource "aws_lb_listener_rule" "color" {
  for_each = local.colors

  listener_arn = aws_lb_listener.http.arn
  priority     = each.key == "blue" ? 10 : 20

  condition {
    http_header {
      http_header_name = "X-Deploy-Color"
      values           = [each.key]
    }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app[each.key].arn
  }
}
