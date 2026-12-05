output "app_url" {
  value = "http://${aws_lb.app.dns_name}"
}

output "ecs_cluster" {
  value = aws_ecs_cluster.lab.name
}

output "ecs_service" {
  value = aws_ecs_service.app.name
}

output "db_endpoint" {
  value = aws_db_instance.postgres.address
}

output "db_admin_secret_arn" {
  value = aws_db_instance.postgres.master_user_secret[0].secret_arn
}

output "ecs_asg" {
  description = "Find an online ECS host to use as the SSM bootstrap tunnel."
  value       = aws_autoscaling_group.ecs.name
}

output "log_group" {
  value = aws_cloudwatch_log_group.app.name
}
