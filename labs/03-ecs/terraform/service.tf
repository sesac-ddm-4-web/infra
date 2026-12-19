resource "aws_cloudwatch_log_group" "app" {
  name              = "/sesac/day3/${var.name}"
  retention_in_days = 7
}

resource "aws_lb" "app" {
  name                       = "${var.name}-alb"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.tier["alb"].id]
  subnets                    = [for sn in aws_subnet.public : sn.id]
  drop_invalid_header_fields = true
  depends_on                 = [aws_route_table_association.public]
}

resource "aws_lb_target_group" "app" {
  name        = "${var.name}-app"
  port        = 8080
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = aws_vpc.lab.id
  health_check {
    path                = "/health"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

locals {
  app_container = merge(jsondecode(file("${path.module}/../task-container.json")), {
    image = var.image_uri
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.app.name
        awslogs-region        = var.aws_region
        awslogs-stream-prefix = "app"
      }
    }
    environment = [
      { name = "SPRING_PROFILES_ACTIVE", value = "postgres" },
      { name = "DB_URL", value = "jdbc:postgresql://${aws_db_instance.postgres.address}:5432/sesac_lab?connectTimeout=3&socketTimeout=5&sslmode=verify-full&sslrootcert=/opt/rds/ca.pem" },
      { name = "DB_USER", value = "sesac_app" },
      { name = "DB_LABEL", value = "Amazon RDS" },
    ]
    secrets = [{ name = "DB_PASSWORD", valueFrom = var.db_secret_arn }]
  })
}

resource "aws_ecs_task_definition" "app" {
  family                   = "${var.name}-app"
  requires_compatibilities = ["EC2"]
  network_mode             = "awsvpc"
  cpu                      = 512
  memory                   = 1024
  execution_role_arn       = aws_iam_role.execution.arn
  container_definitions    = jsonencode([local.app_container])
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }
}

resource "aws_ecs_service" "app" {
  name                               = "${var.name}-app"
  cluster                            = aws_ecs_cluster.lab.id
  launch_type                        = "EC2"
  desired_count                      = var.initialize_db ? 0 : 1
  task_definition                    = aws_ecs_task_definition.app.arn
  health_check_grace_period_seconds  = 120
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200
  wait_for_steady_state              = true
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  network_configuration {
    subnets          = [for sn in aws_subnet.app : sn.id]
    security_groups  = [aws_security_group.tier["task"].id]
    assign_public_ip = false
  }
  load_balancer {
    target_group_arn = aws_lb_target_group.app.arn
    container_name   = "app"
    container_port   = 8080
  }
  depends_on = [
    aws_lb_listener.http,
    aws_autoscaling_group.ecs,
    aws_db_instance.postgres,
    aws_iam_role_policy_attachment.execution,
    aws_iam_role_policy.db_secret,
    aws_vpc_security_group_ingress_rule.db_from_task,
    aws_vpc_security_group_ingress_rule.task_from_alb,
    aws_vpc_security_group_egress_rule.alb_to_task,
    aws_vpc_security_group_egress_rule.private_out,
  ]
  timeouts {
    create = "20m"
    update = "20m"
  }
}
