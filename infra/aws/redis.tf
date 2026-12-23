locals {
  stores = {
    # May lose anything at any time, so it has no copy.
    cache = { policy = "allkeys-lru", nodes = 1, snapshots = 0 }
    # A copy can miss the last second. What is left to do is also in PostgreSQL, and is put in the queue again.
    queue = { policy = "noeviction", nodes = 2, snapshots = 7 }
  }
  redis_url = {
    for name, store in aws_elasticache_replication_group.promotion :
    name => "rediss://${store.primary_endpoint_address}:6379/0"
  }
}

resource "aws_elasticache_subnet_group" "promotion" {
  name       = local.name
  subnet_ids = [for subnet in aws_subnet.private : subnet.id]
}

resource "aws_elasticache_parameter_group" "promotion" {
  for_each = local.stores
  name     = "${local.name}-${each.key}"
  family   = "valkey8"
  parameter {
    name  = "maxmemory-policy"
    value = each.value.policy
  }
}

# ElastiCache does not offer Redis 8. Valkey 8 has every command that this project uses.
resource "aws_elasticache_replication_group" "promotion" {
  # checkov:skip=CKV_AWS_31:Only the security groups of the API and the workers reach it. Signing in is the next step.
  # checkov:skip=CKV2_AWS_50:The queue has a copy in another zone. The cache can be lost.
  for_each                   = local.stores
  replication_group_id       = "${local.name}-${each.key}"
  description                = "The ${each.key} of the promotions"
  engine                     = "valkey"
  engine_version             = "8.2"
  node_type                  = "cache.t4g.small"
  parameter_group_name       = aws_elasticache_parameter_group.promotion[each.key].name
  num_cache_clusters         = each.value.nodes
  automatic_failover_enabled = each.value.nodes > 1
  multi_az_enabled           = each.value.nodes > 1
  snapshot_retention_limit   = each.value.snapshots
  subnet_group_name          = aws_elasticache_subnet_group.promotion.name
  security_group_ids         = [local.groups.redis]
  at_rest_encryption_enabled = true
  kms_key_id                 = aws_kms_key.promotion.arn
  transit_encryption_enabled = true
}
