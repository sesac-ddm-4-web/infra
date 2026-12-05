data "aws_ssm_parameter" "ecs_ami" {
  name = "/aws/service/ecs/optimized-ami/amazon-linux-2023/x86_64/recommended/image_id"
}

data "aws_ssm_parameter" "db_ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  db_user_data = replace(
    replace(
      replace(
        replace(file("${path.module}/../scripts/postgres-user-data.sh.in"), "__AWS_REGION__", var.aws_region),
        "__DB_SECRET_ARN__", var.db_secret_arn
      ),
      "__VPC_CIDR__", var.vpc_cidr
    ),
    "__SCHEMA_SQL__", trimspace(file("${path.module}/../../01-ec2/postgres/schema.sql"))
  )
}

resource "aws_instance" "db" {
  ami                         = nonsensitive(data.aws_ssm_parameter.db_ami.value)
  instance_type               = var.db_instance_type
  subnet_id                   = aws_subnet.db.id
  private_ip                  = local.db_private_ip
  associate_public_ip_address = false
  vpc_security_group_ids      = [aws_security_group.tier["db"].id]
  iam_instance_profile        = aws_iam_instance_profile.host["db"].name
  user_data                   = local.db_user_data
  metadata_options {
    http_tokens = "required"
  }
  root_block_device {
    encrypted = true
  }
  tags       = { Name = "${var.name}-postgres" }
  depends_on = [aws_route_table_association.db, aws_iam_role_policy.db_secret]
}

resource "aws_ecs_cluster" "lab" {
  name = var.name
}

resource "aws_launch_template" "ecs" {
  name_prefix   = "${var.name}-ecs-"
  image_id      = nonsensitive(data.aws_ssm_parameter.ecs_ami.value)
  instance_type = var.ecs_instance_type
  iam_instance_profile {
    name = aws_iam_instance_profile.host["ecs"].name
  }
  metadata_options {
    http_tokens = "required"
  }
  network_interfaces {
    associate_public_ip_address = false
    security_groups             = [aws_security_group.tier["ecs-host"].id]
  }
  user_data = base64encode(<<-USERDATA
    #!/usr/bin/env bash
    mkdir -p /etc/ecs
    cat > /etc/ecs/ecs.config <<'ECS_CONFIG'
    ECS_CLUSTER=${aws_ecs_cluster.lab.name}
    ECS_ENABLE_AWSLOGS_EXECUTIONROLE_OVERRIDE=true
    ECS_AWSVPC_BLOCK_IMDS=true
    ECS_CONFIG
  USERDATA
  )
  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.name}-ecs-node" }
  }
}

resource "aws_autoscaling_group" "ecs" {
  name                = "${var.name}-ecs"
  desired_capacity    = 1
  min_size            = 1
  max_size            = 2
  vpc_zone_identifier = [for sn in aws_subnet.app : sn.id]
  launch_template {
    id      = aws_launch_template.ecs.id
    version = tostring(aws_launch_template.ecs.latest_version)
  }
  depends_on = [aws_route_table_association.app, aws_iam_role_policy_attachment.ecs_host]
}
