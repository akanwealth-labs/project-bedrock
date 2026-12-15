# The cart service's connection string, "<endpoint>:6379". The deploy step
# reads it from here, so the endpoint never has to be committed to Git.
resource "aws_secretsmanager_secret" "cart_redis" {
  name                    = "project-bedrock/cart-redis"
  description             = "Online Boutique cartservice Redis address"
  recovery_window_in_days = 0 # delete at once on destroy, so the name is free for the next apply
}

resource "aws_secretsmanager_secret_version" "cart_redis" {
  secret_id     = aws_secretsmanager_secret.cart_redis.id
  secret_string = "${aws_elasticache_cluster.cart.cache_nodes[0].address}:6379"
}
