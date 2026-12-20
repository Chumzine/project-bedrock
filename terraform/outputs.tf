data "aws_caller_identity" "current" {}

output "region" {
  value = var.region
}

output "cluster_name" {
  value = aws_eks_cluster.main.name
}

output "cluster_endpoint" {
  value = aws_eks_cluster.main.endpoint
}

output "vpc_id" {
  value = aws_vpc.main.id
}

output "ecr_repository_prefix" {
  value = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.region}.amazonaws.com/project-bedrock"
}

output "redis_endpoint" {
  value = aws_elasticache_cluster.redis.cache_nodes[0].address
}

output "redis_secret_name" {
  value = aws_secretsmanager_secret.redis.name
}

output "github_actions_role_arn" {
  value = aws_iam_role.github_actions.arn
}
# Project Bedrock infrastructure
