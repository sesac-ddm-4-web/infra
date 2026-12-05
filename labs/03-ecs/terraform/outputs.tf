output "app_url" {
  value = "http://${aws_lb.app.dns_name}"
}

output "ecs_cluster" {
  value = aws_ecs_cluster.lab.name
}

output "ecs_service" {
  value = aws_ecs_service.app.name
}

output "db_instance_id" {
  value = aws_instance.db.id
}

output "db_private_ip" {
  value = aws_instance.db.private_ip
}

output "log_group" {
  value = aws_cloudwatch_log_group.app.name
}
