variable "aws_region" {
  description = "AWS region for the ECR repository."
  type        = string
  default     = "ap-south-1"
}

variable "github_repo" {
  description = "GitHub repository allowed to push images, as owner/name."
  type        = string
  default     = "shivangknows/shvaas"
}

variable "ecr_repository_name" {
  description = "Name of the ECR repository that receives the scanned client image."
  type        = string
  default     = "shvaas-client"
}

variable "create_oidc_provider" {
  description = "Set to false if this AWS account already has the GitHub OIDC provider (an account can only have one)."
  type        = bool
  default     = true
}
