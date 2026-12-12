# Week 11 dashboard and alarm, now in Terraform and pointed at the final names.
# Because of blue/green there are two services, so the graphs show both.
locals {
  cluster = aws_ecs_cluster.main.name
  alb_dim = aws_lb.main.arn_suffix
  service_metric = {
    for c in local.colors : c => ["AWS/ECS", "CPUUtilization", "ServiceName", "${local.name}-${c}", "ClusterName", local.cluster]
  }
}

resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "${local.name}-dashboard"
  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric", x = 0, y = 0, width = 12, height = 6
        properties = {
          title       = "ECS CPU Utilization"
          region      = var.region
          period      = 60
          stat        = "Average"
          metrics     = [for c in ["blue", "green"] : local.service_metric[c]]
          annotations = { horizontal = [{ label = "Alarm threshold", value = 70 }] }
        }
      },
      {
        type = "metric", x = 12, y = 0, width = 12, height = 6
        properties = {
          title  = "Running Tasks (Container Insights)"
          region = var.region
          period = 60
          stat   = "Average"
          metrics = [for c in ["blue", "green"] :
            ["ECS/ContainerInsights", "RunningTaskCount", "ServiceName", "${local.name}-${c}", "ClusterName", local.cluster]
          ]
        }
      },
      {
        type = "metric", x = 0, y = 6, width = 12, height = 6
        properties = {
          title  = "ALB Requests and 5xx"
          region = var.region
          period = 60
          stat   = "Sum"
          metrics = [
            ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", local.alb_dim],
            ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", local.alb_dim],
            ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", local.alb_dim],
          ]
        }
      },
      {
        type = "metric", x = 12, y = 6, width = 12, height = 6
        properties = {
          title  = "Healthy Targets by Color"
          region = var.region
          period = 60
          stat   = "Minimum"
          metrics = [for c in ["blue", "green"] :
            ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", aws_lb_target_group.app[c].arn_suffix, "LoadBalancer", local.alb_dim]
          ]
        }
      },
    ]
  })
}

resource "aws_sns_topic" "alerts" {
  name = "${local.name}-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# Same rule as Week 11 (over 70% for two minutes), but it takes the higher of
# the two colors so it keeps working after a cutover.
resource "aws_cloudwatch_metric_alarm" "high_cpu" {
  alarm_name          = "${local.name}-high-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  threshold           = 70
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]

  metric_query {
    id          = "cpu"
    expression  = "MAX([blue, green])"
    label       = "Highest service CPU"
    return_data = true
  }

  dynamic "metric_query" {
    for_each = local.colors
    content {
      id = metric_query.value
      metric {
        namespace   = "AWS/ECS"
        metric_name = "CPUUtilization"
        period      = 60
        stat        = "Average"
        dimensions = {
          ServiceName = "${local.name}-${metric_query.value}"
          ClusterName = local.cluster
        }
      }
    }
  }
}

# Users seeing errors matters more than CPU, so this one watches the ALB.
resource "aws_cloudwatch_metric_alarm" "errors" {
  alarm_name          = "${local.name}-5xx"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  threshold           = 5
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]

  metric_query {
    id          = "errors"
    expression  = "FILL(elb, 0) + FILL(target, 0)"
    label       = "5xx responses"
    return_data = true
  }

  metric_query {
    id = "elb"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_ELB_5XX_Count"
      period      = 60
      stat        = "Sum"
      dimensions  = { LoadBalancer = local.alb_dim }
    }
  }

  metric_query {
    id = "target"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      period      = 60
      stat        = "Sum"
      dimensions  = { LoadBalancer = local.alb_dim }
    }
  }
}
