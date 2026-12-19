resource "aws_elasticache_subnet_group" "cache" {
  name       = "bedrock-cache-subnets"
  subnet_ids = aws_subnet.private[*].id
}

resource "aws_security_group" "cache" {
  name        = "bedrock-cache-sg"
  description = "Redis access from inside the VPC"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "Redis from VPC"
    from_port   = 6379
    to_port     = 6379
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/16"]
  }

  tags = {
    Name = "bedrock-cache-sg"
  }
}

# Do NOT set port (emulator picks a random one; AWS defaults to 6379).
# Transit encryption is off by default; leave it that way or the cart breaks.
resource "aws_elasticache_cluster" "redis" {
  cluster_id           = "bedrock-cart-redis"
  engine               = "redis"
  engine_version       = "7.1"
  node_type            = "cache.t4g.micro"
  num_cache_nodes      = 1
  parameter_group_name = "default.redis7"
  subnet_group_name    = aws_elasticache_subnet_group.cache.name
  security_group_ids   = [aws_security_group.cache.id]
}
