# ---------- Conteneur UI (cluster "ui") ----------

resource "aws_ecs_task_definition" "ui" {
  family                   = "${local.name}-ui"
  network_mode             = "bridge"
  requires_compatibilities = ["EC2"]
  execution_role_arn       = local.lab_role_arn
  task_role_arn            = local.lab_role_arn

  container_definitions = jsonencode([
    {
      name      = "ui"
      image     = "${aws_ecr_repository.repo["ui"].repository_url}:${var.image_tag}"
      essential = true
      cpu       = 128
      memory    = 256

      # hostPort 0 : Docker choisit un port libre, l'ALB le retrouve tout seul.
      portMappings = [{ containerPort = 5000, hostPort = 0, protocol = "tcp" }]

      environment = [
        { name = "USER_URL", value = local.internal_url.user },
        { name = "POST_URL", value = local.internal_url.post },
        { name = "FEED_URL", value = local.internal_url.feed },
        { name = "SECRET_KEY", value = random_password.ui_secret_key.result },
        { name = "FLASK_DEBUG", value = "0" },
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs["ui"].name
          "awslogs-region"        = var.region
          "awslogs-stream-prefix" = "ecs"
        }
      }
    }
  ])
}

resource "aws_ecs_service" "ui" {
  name            = "ui"
  cluster         = aws_ecs_cluster.this["ui"].id
  task_definition = aws_ecs_task_definition.ui.arn
  desired_count   = var.ui_desired_count

  # Mise à jour sans coupure : le nouveau conteneur démarre avant l'arrêt de l'ancien.
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200
  health_check_grace_period_seconds  = 60

  capacity_provider_strategy {
    capacity_provider = aws_ecs_capacity_provider.this["ui"].name
    weight            = 1
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.ui.arn
    container_name   = "ui"
    container_port   = 5000
  }

  depends_on = [
    aws_lb_listener.public,
    aws_ecs_cluster_capacity_providers.this,
  ]
}

# ---------- Microservices USER, POST, FEED (cluster "ms") ----------

resource "aws_ecs_task_definition" "ms" {
  for_each = local.services

  family                   = "${local.name}-${each.key}"
  network_mode             = "bridge"
  requires_compatibilities = ["EC2"]
  execution_role_arn       = local.lab_role_arn
  task_role_arn            = local.lab_role_arn

  # Le volume EFS de ce service : son point d'accès, donc son propre dossier.
  volume {
    name = "data"

    efs_volume_configuration {
      file_system_id     = aws_efs_file_system.data.id
      transit_encryption = "ENABLED"

      authorization_config {
        access_point_id = aws_efs_access_point.db[each.key].id
        iam             = "DISABLED"
      }
    }
  }

  container_definitions = jsonencode([
    {
      name      = each.key
      image     = "${aws_ecr_repository.repo[each.key].repository_url}:${var.image_tag}"
      essential = true
      cpu       = 128
      memory    = 256

      portMappings = [{ containerPort = each.value.port, hostPort = 0, protocol = "tcp" }]

      # JWT_SECRET est identique pour les 3 services. DB_PATH pointe vers le volume EFS.
      # Seul FEED appelle les autres services, il a donc besoin de USER_URL et POST_URL.
      environment = [
        for k, v in merge(
          {
            JWT_SECRET = random_password.jwt_secret.result
            DB_PATH    = "/data/${each.value.db}"
          },
          each.key == "feed" ? {
            USER_URL = local.internal_url.user
            POST_URL = local.internal_url.post
          } : {}
        ) : { name = k, value = v }
      ]

      mountPoints = [{ sourceVolume = "data", containerPath = "/data", readOnly = false }]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs[each.key].name
          "awslogs-region"        = var.region
          "awslogs-stream-prefix" = "ecs"
        }
      }
    }
  ])
}

resource "aws_ecs_service" "ms" {
  for_each = local.services

  name            = each.key
  cluster         = aws_ecs_cluster.this["ms"].id
  task_definition = aws_ecs_task_definition.ms[each.key].arn
  desired_count   = 1 # SQLite : une seule instance par service, sinon plusieurs écrivains

  # À la mise à jour, l'ancien conteneur s'arrête avant le nouveau :
  # deux conteneurs ne doivent jamais écrire dans le même fichier SQLite.
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100
  health_check_grace_period_seconds  = 60

  capacity_provider_strategy {
    capacity_provider = aws_ecs_capacity_provider.this["ms"].name
    weight            = 1
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.ms[each.key].arn
    container_name   = each.key
    container_port   = each.value.port
  }

  depends_on = [
    aws_lb_listener.internal,
    aws_ecs_cluster_capacity_providers.this,
    aws_efs_mount_target.data,
  ]
}
