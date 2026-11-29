# Stage 9: keyless release. GitHub Actions proves who it is with a short-lived
# OIDC token, AWS hands back temporary credentials, and no AWS key is stored
# anywhere. The role below only trusts this repo's main branch.

# ---------- Container registry ----------
resource "aws_ecr_repository" "client" {
  name                 = var.ecr_repository_name
  image_tag_mutability = "IMMUTABLE" # a pushed tag can never be overwritten

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "KMS" # AWS managed key for ECR
  }
}

resource "aws_ecr_lifecycle_policy" "client" {
  repository = aws_ecr_repository.client.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep only the 20 most recent images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 20
      }
      action = { type = "expire" }
    }]
  })
}

# ---------- GitHub OIDC trust ----------
resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 1 : 0

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 0 : 1

  url = "https://token.actions.githubusercontent.com"
}

locals {
  oidc_provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
}

data "aws_iam_policy_document" "github_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Only workflow runs on the main branch of this one repo can assume the role.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repo}:ref:refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "github_release" {
  name                 = "shvaas-github-release"
  assume_role_policy   = data.aws_iam_policy_document.github_trust.json
  max_session_duration = 3600
}

# ---------- Least-privilege permissions: push to this one repository ----------
data "aws_iam_policy_document" "ecr_push" {
  # checkov:skip=CKV_AWS_356:ecr:GetAuthorizationToken does not support resource-level permissions, so "*" is required for this single action.
  # checkov:skip=CKV_AWS_111:Same reason. Every write action below is limited to one repository ARN.
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "PushToSingleRepository"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
    ]
    resources = [aws_ecr_repository.client.arn]
  }
}

resource "aws_iam_role_policy" "ecr_push" {
  name   = "ecr-push-shvaas-client"
  role   = aws_iam_role.github_release.id
  policy = data.aws_iam_policy_document.ecr_push.json
}
