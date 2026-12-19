data "aws_ssm_parameter" "ecs_ami" {
  name = "/aws/service/ecs/optimized-ami/amazon-linux-2023/x86_64/recommended/image_id"
}

resource "aws_ecs_cluster" "lab" {
  name = var.name
}

resource "aws_launch_template" "ecs" {
  name_prefix   = "${var.name}-ecs-"
  image_id      = nonsensitive(data.aws_ssm_parameter.ecs_ami.value)
  instance_type = var.ecs_instance_type
  iam_instance_profile {
    name = aws_iam_instance_profile.host.name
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
