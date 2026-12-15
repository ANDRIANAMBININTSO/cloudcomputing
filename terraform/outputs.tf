output "app_url" {
  description = "Adresse publique de l'application"
  value       = "http://${aws_lb.public.dns_name}"
}

output "internal_alb_dns" {
  description = "Adresse de l'ALB interne (visible seulement depuis le VPC)"
  value       = aws_lb.internal.dns_name
}

output "ecr_repositories" {
  description = "Adresses des dépôts d'images : c'est là que tu pousses tes images"
  value       = { for k, r in aws_ecr_repository.repo : k => r.repository_url }
}

output "ecr_registry" {
  description = "Adresse du registre ECR, pour docker login"
  value       = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.region}.amazonaws.com"
}
