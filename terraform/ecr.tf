# ---------- Dépôts d'images Docker (ECR) ----------
# Un dépôt par image : ui, user, post, feed.

resource "aws_ecr_repository" "repo" {
  for_each = toset(["ui", "user", "post", "feed"])

  name         = "${local.name}-${each.key}"
  force_delete = true # permet "terraform destroy" même s'il reste des images

  image_scanning_configuration {
    scan_on_push = true
  }
}

# Logs des conteneurs
resource "aws_cloudwatch_log_group" "ecs" {
  for_each = toset(["ui", "user", "post", "feed"])

  name              = "/ecs/${local.name}/${each.key}"
  retention_in_days = var.log_retention_days
}
