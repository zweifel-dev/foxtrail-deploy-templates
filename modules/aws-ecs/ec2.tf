# capacity = "ec2": the tasks run on ECS-optimized Amazon Linux 2023 x86_64
# instances in an Auto Scaling group, which an ECS capacity provider with
# managed scaling grows and shrinks. The tasks keep the awsvpc network mode,
# so each has its own network interface and security group as on Fargate;
# the instances themselves accept no connections. /data stays on EFS.

data "aws_ssm_parameter" "ecs_ami" {
  count = !local.fargate && var.ami_id == null ? 1 : 0

  name = "/aws/service/ecs/optimized-ami/amazon-linux-2023/recommended/image_id"
}

locals {
  ami_id = local.fargate ? null : (var.ami_id != null ? var.ami_id : nonsensitive(data.aws_ssm_parameter.ecs_ami[0].value))
}

# The instances' role: registers with the cluster, and lets Session Manager
# open a shell (no SSH, no inbound port).
resource "aws_iam_role" "instance" {
  count = local.fargate ? 0 : 1

  name = "${var.name}-instance"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "instance" {
  for_each = local.fargate ? toset([]) : toset([
    "service-role/AmazonEC2ContainerServiceforEC2Role",
    "AmazonSSMManagedInstanceCore",
  ])

  role       = aws_iam_role.instance[0].name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/${each.value}"
}

resource "aws_iam_instance_profile" "instance" {
  count = local.fargate ? 0 : 1

  name = "${var.name}-instance"
  role = aws_iam_role.instance[0].name
  tags = var.tags
}

resource "aws_security_group" "instance" {
  count = local.fargate ? 0 : 1

  name        = "${var.name}-instance"
  description = "Foxtrail ECS instances: no inbound, outbound to ECS, SSM and the registries"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-instance" })
}

resource "aws_vpc_security_group_egress_rule" "instance" {
  count = local.fargate ? 0 : 1

  security_group_id = aws_security_group.instance[0].id
  description       = "Outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_launch_template" "ec2" {
  count = local.fargate ? 0 : 1

  name_prefix   = "${var.name}-"
  image_id      = local.ami_id
  instance_type = local.instance_type

  iam_instance_profile {
    arn = aws_iam_instance_profile.instance[0].arn
  }

  vpc_security_group_ids = [aws_security_group.instance[0].id]

  # IMDSv2 only, and the tasks cannot reach the instance's metadata (and so
  # its role): they use their own task roles.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size           = var.root_volume_size
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  user_data = base64encode(<<-EOT
    #!/bin/bash
    cat >>/etc/ecs/ecs.config <<'CONFIG'
    ECS_CLUSTER=${aws_ecs_cluster.this[0].name}
    ECS_AWSVPC_BLOCK_IMDS=true
    ECS_ENABLE_CONTAINER_METADATA=true
    CONFIG
  EOT
  )

  tag_specifications {
    resource_type = "instance"
    tags          = merge(var.tags, { Name = "${var.name}-ecs" })
  }

  tag_specifications {
    resource_type = "volume"
    tags          = merge(var.tags, { Name = "${var.name}-ecs" })
  }

  tags = var.tags
}

resource "aws_autoscaling_group" "ec2" {
  count = local.fargate ? 0 : 1

  name                = "${var.name}-ecs"
  vpc_zone_identifier = var.private_subnet_ids
  min_size            = 0
  max_size            = var.max_instances

  # The capacity provider manages the instances: it protects those running
  # tasks from scale-in and sets the desired count.
  protect_from_scale_in = true
  force_delete          = true

  launch_template {
    id      = aws_launch_template.ec2[0].id
    version = aws_launch_template.ec2[0].latest_version
  }

  # A new launch template (instance type or AMI) replaces the instance: the
  # new one starts first, then ECS moves the tasks and the old one stops.
  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage       = 100
      max_healthy_percentage       = 200
      scale_in_protected_instances = "Refresh"
    }
  }

  tag {
    key                 = "AmazonECSManaged"
    value               = "true"
    propagate_at_launch = true
  }

  dynamic "tag" {
    for_each = var.tags
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }

  lifecycle {
    ignore_changes = [desired_capacity]
  }
}

resource "aws_ecs_capacity_provider" "ec2" {
  count = local.fargate ? 0 : 1

  name = "${var.name}-ec2"

  auto_scaling_group_provider {
    auto_scaling_group_arn         = aws_autoscaling_group.ec2[0].arn
    managed_termination_protection = "ENABLED"
    managed_draining               = "ENABLED"

    managed_scaling {
      status                    = "ENABLED"
      target_capacity           = 100
      minimum_scaling_step_size = 1
      maximum_scaling_step_size = 1
    }
  }

  tags = var.tags
}

resource "aws_ecs_cluster_capacity_providers" "ec2" {
  count = local.fargate ? 0 : 1

  cluster_name       = aws_ecs_cluster.this[0].name
  capacity_providers = [aws_ecs_capacity_provider.ec2[0].name]

  default_capacity_provider_strategy {
    capacity_provider = aws_ecs_capacity_provider.ec2[0].name
    weight            = 1
  }
}
