locals {
  # Keep policy JSON deterministic in plans without querying any AWS data source.
  trust_ec2 = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
  trust_tasks = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
    }]
  })
  db_secret_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = var.db_secret_arn
    }]
  })
}

resource "aws_iam_role" "infra_host" {
  name               = "${var.name}-ecs-host"
  assume_role_policy = local.trust_ec2
}

resource "aws_iam_instance_profile" "host" {
  name = aws_iam_role.infra_host.name
  role = aws_iam_role.infra_host.name
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.infra_host.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "ecs_host" {
  role       = aws_iam_role.infra_host.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEC2ContainerServiceforEC2Role"
}

resource "aws_iam_role" "execution" {
  name               = "${var.name}-task-execution"
  assume_role_policy = local.trust_tasks
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "db_secret" {
  name   = "read-lab-db-secret"
  role   = aws_iam_role.execution.name
  policy = local.db_secret_policy
}
