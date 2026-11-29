output "ecr_repository_url" {
  description = "Registry URL of the client image repository."
  value       = aws_ecr_repository.client.repository_url
}

output "github_release_role_arn" {
  description = "Put this in the GitHub repository variable AWS_ROLE_ARN."
  value       = aws_iam_role.github_release.arn
}

output "aws_region" {
  description = "Put this in the GitHub repository variable AWS_REGION."
  value       = var.aws_region
}
