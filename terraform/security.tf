# ---------- Groupes de sécurité ----------
# Chemin autorisé :  internet -> ALB public -> UI -> ALB interne -> microservices -> EFS
# Les règles sont des ressources séparées : certains groupes se référencent
# mutuellement (FEED appelle USER et POST à travers l'ALB interne).

resource "aws_security_group" "alb_public" {
  name        = "${local.name}-alb-public"
  description = "ALB public : HTTP depuis internet"
  vpc_id      = aws_vpc.main.id
}

resource "aws_security_group" "ui" {
  name        = "${local.name}-ui"
  description = "Machines du cluster ECS UI"
  vpc_id      = aws_vpc.main.id
}

resource "aws_security_group" "alb_internal" {
  name        = "${local.name}-alb-internal"
  description = "ALB interne : appels de l'UI et des microservices"
  vpc_id      = aws_vpc.main.id
}

resource "aws_security_group" "ms" {
  name        = "${local.name}-ms"
  description = "Machines du cluster ECS des microservices"
  vpc_id      = aws_vpc.main.id
}

resource "aws_security_group" "efs" {
  name        = "${local.name}-efs"
  description = "Stockage EFS des bases SQLite"
  vpc_id      = aws_vpc.main.id
}

# Internet -> ALB public (HTTP)
resource "aws_vpc_security_group_ingress_rule" "alb_public_http" {
  security_group_id = aws_security_group.alb_public.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

# ALB public -> UI (ports dynamiques attribués par Docker)
resource "aws_vpc_security_group_ingress_rule" "ui_from_alb" {
  security_group_id            = aws_security_group.ui.id
  referenced_security_group_id = aws_security_group.alb_public.id
  ip_protocol                  = "tcp"
  from_port                    = 32768
  to_port                      = 65535
}

# UI -> ALB interne (ports 5001 à 5003)
resource "aws_vpc_security_group_ingress_rule" "alb_internal_from_ui" {
  security_group_id            = aws_security_group.alb_internal.id
  referenced_security_group_id = aws_security_group.ui.id
  ip_protocol                  = "tcp"
  from_port                    = 5001
  to_port                      = 5003
}

# Microservices (FEED) -> ALB interne
resource "aws_vpc_security_group_ingress_rule" "alb_internal_from_ms" {
  security_group_id            = aws_security_group.alb_internal.id
  referenced_security_group_id = aws_security_group.ms.id
  ip_protocol                  = "tcp"
  from_port                    = 5001
  to_port                      = 5003
}

# ALB interne -> microservices (ports dynamiques)
resource "aws_vpc_security_group_ingress_rule" "ms_from_alb" {
  security_group_id            = aws_security_group.ms.id
  referenced_security_group_id = aws_security_group.alb_internal.id
  ip_protocol                  = "tcp"
  from_port                    = 32768
  to_port                      = 65535
}

# Microservices -> EFS (NFS)
resource "aws_vpc_security_group_ingress_rule" "efs_from_ms" {
  security_group_id            = aws_security_group.efs.id
  referenced_security_group_id = aws_security_group.ms.id
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
}

# Sortie libre pour les 4 groupes qui en ont besoin
resource "aws_vpc_security_group_egress_rule" "all" {
  for_each = {
    alb_public   = aws_security_group.alb_public.id
    ui           = aws_security_group.ui.id
    alb_internal = aws_security_group.alb_internal.id
    ms           = aws_security_group.ms.id
  }

  security_group_id = each.value
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
