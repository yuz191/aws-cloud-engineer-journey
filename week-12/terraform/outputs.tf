output "url" {
  value = "http://${aws_lb.main.dns_name}"
}

output "ecr_repository_url" {
  value = aws_ecr_repository.app.repository_url
}

output "deploy_role_arn" {
  value = aws_iam_role.deploy.arn
}

output "cluster" {
  value = aws_ecs_cluster.main.name
}

output "listener_arn" {
  value = aws_lb_listener.http.arn
}
