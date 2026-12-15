resource "aws_elasticache_subnet_group" "cart" {
  name       = "bedrock-cache-subnets"
  subnet_ids = [for s in aws_subnet.private : s.id]
}

# Inbound Redis from inside the VPC only. No egress rule: security groups are
# stateful, so replies still flow, and Redis never opens outbound connections.
resource "aws_security_group" "cache" {
  name        = "bedrock-cache-sg"
  description = "Redis 6379 from inside the project-bedrock VPC only"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "bedrock-cache-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "cache_redis" {
  security_group_id = aws_security_group.cache.id
  description       = "Redis from the VPC"
  ip_protocol       = "tcp"
  from_port         = 6379
  to_port           = 6379
  cidr_ipv4         = "10.0.0.0/16"
}

# The cart service speaks plain Redis, so transit encryption stays off.
# port is not set: AWS defaults to 6379, and setting it makes the emulator
# (which picks a random port) show a change on every plan.
resource "aws_elasticache_cluster" "cart" {
  cluster_id                 = "bedrock-cart-redis"
  engine                     = "redis"
  node_type                  = "cache.t4g.micro"
  num_cache_nodes            = 1
  transit_encryption_enabled = false
  subnet_group_name          = aws_elasticache_subnet_group.cart.name
  security_group_ids         = [aws_security_group.cache.id]
  apply_immediately          = true
}
