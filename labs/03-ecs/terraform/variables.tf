variable "aws_region" {
  type    = string
  default = "ap-northeast-2"
  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]+$", var.aws_region))
    error_message = "Use a commercial AWS region name."
  }
}

variable "name" {
  description = "Unique lab prefix, separate from the earlier manual lab."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,19}$", var.name))
    error_message = "Use 2–20 lowercase letters, numbers or hyphens, starting with a letter."
  }
}

variable "vpc_cidr" {
  type    = string
  default = "10.61.0.0/16"
  validation {
    condition     = can(regex("^10\\.[0-9]{1,3}\\.0\\.0/16$", var.vpc_cidr)) && can(cidrsubnet(var.vpc_cidr, 8, 32))
    error_message = "Choose a non-overlapping 10.x.0.0/16 for this lab."
  }
}

variable "allowed_http_cidr" {
  description = "Source IPv4 CIDR allowed to access the classroom ALB."
  type        = string
  validation {
    condition     = can(cidrhost(var.allowed_http_cidr, 0)) && can(regex("^[0-9.]+/([1-9]|[12][0-9]|3[0-2])$", var.allowed_http_cidr))
    error_message = "Set a restricted IPv4 CIDR (usually your public IP /32)."
  }
}

variable "image_uri" {
  description = "Existing Linux x86_64 image in ECR, specified by digest."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com/[a-z0-9/._-]+@sha256:[a-f0-9]{64}$", var.image_uri))
    error_message = "Use a full ECR image URI with an @sha256 digest."
  }
}

variable "db_secret_arn" {
  description = "Existing same-region Secrets Manager secret ARN, not its value."
  type        = string
  validation {
    condition     = can(regex("^arn:aws:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:[A-Za-z0-9/_+=.@-]+$", var.db_secret_arn))
    error_message = "Use the full ARN of the plain-string lab DB password secret."
  }
}

variable "ecs_instance_type" {
  type    = string
  default = "t3.medium"
}

variable "rds_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "initialize_db" {
  description = "Allow a temporary ECS-host SSM tunnel and keep app tasks at zero. Set false after preparing the database."
  type        = bool
  default     = true
}
