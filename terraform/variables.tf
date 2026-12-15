variable "region" {
  description = "Région AWS (le Learner Lab fonctionne en général en us-east-1)"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Préfixe des noms de ressources (minuscules, chiffres et tirets, 22 caractères max)"
  type        = string
  default     = "fil-actualite"

  validation {
    # Les noms d'ALB et de target group sont limités à 32 caractères
    condition     = can(regex("^[a-z][a-z0-9-]{1,21}$", var.project_name))
    error_message = "project_name : minuscules, chiffres et tirets, 2 à 22 caractères, commence par une lettre."
  }
}

variable "vpc_cidr" {
  description = "Plage d'adresses du réseau (VPC)"
  type        = string
  default     = "10.0.0.0/16"
}

variable "instance_type" {
  description = "Type des machines EC2 qui hébergent les conteneurs"
  type        = string
  default     = "t3.small"
}

variable "image_tag" {
  description = "Tag des images Docker dans ECR"
  type        = string
  default     = "latest"
}

variable "ui_desired_count" {
  description = "Nombre de conteneurs UI"
  type        = number
  default     = 1
}

variable "log_retention_days" {
  description = "Durée de conservation des logs CloudWatch"
  type        = number
  default     = 7
}

# AWS Academy / Learner Lab : on ne peut pas créer de rôles IAM,
# on réutilise ceux qui existent déjà dans le compte.
variable "lab_role_name" {
  description = "Rôle IAM existant utilisé par les tâches ECS"
  type        = string
  default     = "LabRole"
}

variable "lab_instance_profile_name" {
  description = "Instance profile existant utilisé par les machines EC2"
  type        = string
  default     = "LabInstanceProfile"
}
