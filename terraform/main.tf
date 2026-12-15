data "aws_caller_identity" "current" {}

data "aws_availability_zones" "available" {
  state = "available"
}

# Image Linux "ECS-optimized" : elle contient déjà Docker et l'agent ECS.
data "aws_ami" "ecs" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-ecs-hvm-*-kernel-*-x86_64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

# Secrets générés par Terraform : rien à saisir, rien à écrire dans le code.
# Attention : ils sont stockés dans le fichier d'état (terraform.tfstate), à ne pas commiter.
resource "random_password" "jwt_secret" {
  length  = 48
  special = false
}

resource "random_password" "ui_secret_key" {
  length  = 48
  special = false
}

locals {
  name         = var.project_name
  azs          = slice(data.aws_availability_zones.available.names, 0, 2)
  lab_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.lab_role_name}"

  # Les 3 microservices du second cluster ECS.
  #  - port : port du conteneur ET port d'écoute de l'ALB interne
  #  - db   : nom du fichier SQLite, stocké sur EFS dans /data
  services = {
    user = { port = 5001, db = "users.db" }
    post = { port = 5002, db = "posts.db" }
    feed = { port = 5003, db = "feed.db" }
  }

  # Les deux clusters ECS : un pour l'UI, un pour les microservices.
  clusters = {
    ui = { sg_id = aws_security_group.ui.id }
    ms = { sg_id = aws_security_group.ms.id }
  }

  # Adresses des microservices vues depuis l'UI et FEED : l'ALB interne,
  # avec un port d'écoute par service.
  internal_url = {
    user = "http://${aws_lb.internal.dns_name}:${local.services.user.port}"
    post = "http://${aws_lb.internal.dns_name}:${local.services.post.port}"
    feed = "http://${aws_lb.internal.dns_name}:${local.services.feed.port}"
  }
}
