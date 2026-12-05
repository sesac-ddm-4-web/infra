mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["ap-northeast-2a", "ap-northeast-2c"] }
  }
  mock_data "aws_ssm_parameter" {
    defaults = { value = "ami-0123456789abcdef0" }
  }
}

variables {
  name              = "day3-test"
  allowed_http_cidr = "198.51.100.10/32"
  image_uri         = "123456789012.dkr.ecr.ap-northeast-2.amazonaws.com/sesac-test@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  db_secret_arn     = "arn:aws:secretsmanager:ap-northeast-2:123456789012:secret:day3-test-ABC123"
}

run "bootstrap_private_rds" {
  command = plan

  assert {
    condition     = aws_ecs_service.app.launch_type == "EC2" && aws_ecs_task_definition.app.requires_compatibilities == toset(["EC2"])
    error_message = "The reproducible lab must use EC2 capacity."
  }
  assert {
    condition     = aws_ecs_task_definition.app.network_mode == "awsvpc" && aws_lb_target_group.app.target_type == "ip"
    error_message = "The ALB should target task ENI addresses."
  }
  assert {
    condition     = !aws_db_instance.postgres.publicly_accessible && !aws_ecs_service.app.network_configuration[0].assign_public_ip
    error_message = "RDS and ECS tasks must not use public IPs."
  }
  assert {
    condition     = aws_vpc_security_group_ingress_rule.db_from_task.from_port == 5432 && aws_vpc_security_group_ingress_rule.task_from_alb.from_port == 8080
    error_message = "The ALB → task → PostgreSQL ports must match the lab app."
  }
  assert {
    condition     = local.app_container.secrets[0].valueFrom == var.db_secret_arn && !contains([for e in local.app_container.environment : e.name], "DB_PASSWORD")
    error_message = "The application must receive its DB password via a secret reference."
  }
  assert {
    condition     = aws_db_instance.postgres.manage_master_user_password && aws_ecs_service.app.desired_count == 0 && length(aws_vpc_security_group_ingress_rule.db_bootstrap) == 1
    error_message = "Use a managed master secret and the one-time SSM access before starting the app."
  }
}

run "serve_without_the_db_bootstrap_path" {
  command = plan

  variables {
    initialize_db = false
  }

  assert {
    condition     = aws_ecs_service.app.launch_type == "EC2" && aws_ecs_service.app.desired_count == 1
    error_message = "Start one task on EC2 after the RDS schema is ready."
  }
  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.db_bootstrap) == 0
    error_message = "Remove the temporary host-to-RDS ingress when starting the service."
  }
}
