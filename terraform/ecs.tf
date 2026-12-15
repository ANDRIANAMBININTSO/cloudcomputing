# ---------- Clusters ECS (sur machines EC2) ----------
# Chaque cluster a : un launch template (comment démarrer une machine),
# un auto scaling group (combien de machines) et un capacity provider
# (le lien entre le cluster et l'auto scaling group).

resource "aws_ecs_cluster" "this" {
  for_each = local.clusters

  name = "${local.name}-${each.key}"
}

resource "aws_launch_template" "ecs" {
  for_each = local.clusters

  name_prefix   = "${local.name}-${each.key}-"
  image_id      = data.aws_ami.ecs.id
  instance_type = var.instance_type

  iam_instance_profile {
    name = var.lab_instance_profile_name
  }

  vpc_security_group_ids = [each.value.sg_id]

  # Au démarrage, la machine s'enregistre dans son cluster.
  user_data = base64encode(<<-EOT
    #!/bin/bash
    echo "ECS_CLUSTER=${aws_ecs_cluster.this[each.key].name}" >> /etc/ecs/ecs.config
  EOT
  )

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${local.name}-${each.key}" }
  }
}

resource "aws_autoscaling_group" "ecs" {
  for_each = local.clusters

  name                = "${local.name}-${each.key}"
  vpc_zone_identifier = aws_subnet.private[*].id
  min_size            = 1
  max_size            = 2
  desired_capacity    = 1
  force_delete        = true

  launch_template {
    id      = aws_launch_template.ecs[each.key].id
    version = "$Latest"
  }

  # Ce tag est obligatoire pour que ECS puisse gérer la taille du groupe.
  tag {
    key                 = "AmazonECSManaged"
    value               = "true"
    propagate_at_launch = true
  }

  lifecycle {
    ignore_changes = [desired_capacity] # ECS ajuste lui-même ce nombre
  }
}

resource "aws_ecs_capacity_provider" "this" {
  for_each = local.clusters

  name = "${local.name}-${each.key}"

  auto_scaling_group_provider {
    auto_scaling_group_arn         = aws_autoscaling_group.ecs[each.key].arn
    managed_termination_protection = "DISABLED"

    managed_scaling {
      status                    = "ENABLED"
      target_capacity           = 100
      minimum_scaling_step_size = 1
      maximum_scaling_step_size = 1
    }
  }
}

resource "aws_ecs_cluster_capacity_providers" "this" {
  for_each = local.clusters

  cluster_name       = aws_ecs_cluster.this[each.key].name
  capacity_providers = [aws_ecs_capacity_provider.this[each.key].name]

  default_capacity_provider_strategy {
    capacity_provider = aws_ecs_capacity_provider.this[each.key].name
    weight            = 1
    base              = 1
  }
}
