# ---------- Stockage des bases SQLite : EFS ----------
# Un seul système de fichiers, avec un point d'accès par microservice :
# chaque service ne voit que son propre dossier (/user, /post, /feed),
# monté dans son conteneur sur /data.

resource "aws_efs_file_system" "data" {
  creation_token = "${local.name}-data"
  encrypted      = true

  tags = { Name = "${local.name}-data" }
}

resource "aws_efs_mount_target" "data" {
  count = 2

  file_system_id  = aws_efs_file_system.data.id
  subnet_id       = aws_subnet.private[count.index].id
  security_groups = [aws_security_group.efs.id]
}

resource "aws_efs_access_point" "db" {
  for_each = local.services

  file_system_id = aws_efs_file_system.data.id

  posix_user {
    uid = 0
    gid = 0
  }

  root_directory {
    path = "/${each.key}"

    creation_info {
      owner_uid   = 0
      owner_gid   = 0
      permissions = "755"
    }
  }

  tags = { Name = "${local.name}-${each.key}" }
}
