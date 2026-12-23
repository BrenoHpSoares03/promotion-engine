# There is no internet gateway: nothing here can reach the internet, or be reached from it.
resource "aws_vpc" "promotion" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags                 = { Name = local.name }
}

resource "aws_subnet" "private" {
  for_each          = { for index, zone in var.zones : zone => index }
  vpc_id            = aws_vpc.promotion.id
  availability_zone = each.key
  cidr_block        = cidrsubnet(var.vpc_cidr, 4, each.value)
  tags              = { Name = "${local.name}-${each.key}" }
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.promotion.id
}

resource "aws_route_table_association" "private" {
  for_each       = aws_subnet.private
  subnet_id      = each.value.id
  route_table_id = aws_route_table.private.id
}

# A default group that allows nothing, so forgetting to choose one fails closed.
resource "aws_default_security_group" "closed" {
  vpc_id = aws_vpc.promotion.id
}

resource "aws_flow_log" "network" {
  vpc_id          = aws_vpc.promotion.id
  traffic_type    = "REJECT"
  log_destination = aws_cloudwatch_log_group.promotion["network"].arn
  iam_role_arn    = aws_iam_role.flow_log.arn
}

# The AWS services that the tasks need, reached without leaving the network.
resource "aws_vpc_endpoint" "interface" {
  for_each            = toset(["ecr.api", "ecr.dkr", "logs", "secretsmanager"])
  vpc_id              = aws_vpc.promotion.id
  service_name        = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  private_dns_enabled = true
  subnet_ids          = [for subnet in aws_subnet.private : subnet.id]
  security_group_ids  = [aws_security_group.promotion["endpoints"].id]
}

resource "aws_vpc_endpoint" "images" {
  vpc_id          = aws_vpc.promotion.id
  service_name    = "com.amazonaws.${var.region}.s3"
  route_table_ids = [aws_route_table.private.id]
}

resource "aws_security_group" "promotion" {
  # checkov:skip=CKV2_AWS_5:They are attached through local.groups, which checkov does not follow.
  for_each = {
    balancer  = "The internal load balancer"
    api       = "The API"
    workers   = "Migrations and background processes"
    database  = "PostgreSQL"
    redis     = "The cache and the queue"
    kafka     = "Kafka"
    endpoints = "AWS services"
  }
  name        = "${local.name}-${each.key}"
  description = each.value
  vpc_id      = aws_vpc.promotion.id
}

locals {
  groups = { for name, group in aws_security_group.promotion : name => group.id }
  # Every conversation that is allowed. Anything else is refused.
  conversations = {
    balancer-to-api      = { from = "balancer", to = "api", port = 3000 }
    api-to-database      = { from = "api", to = "database", port = 5432 }
    workers-to-database  = { from = "workers", to = "database", port = 5432 }
    api-to-redis         = { from = "api", to = "redis", port = 6379 }
    workers-to-redis     = { from = "workers", to = "redis", port = 6379 }
    workers-to-kafka     = { from = "workers", to = "kafka", port = 9094 }
    api-to-endpoints     = { from = "api", to = "endpoints", port = 443 }
    workers-to-endpoints = { from = "workers", to = "endpoints", port = 443 }
  }
}

resource "aws_vpc_security_group_egress_rule" "conversation" {
  for_each                     = local.conversations
  description                  = each.key
  security_group_id            = local.groups[each.value.from]
  referenced_security_group_id = local.groups[each.value.to]
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}

resource "aws_vpc_security_group_ingress_rule" "conversation" {
  for_each                     = local.conversations
  description                  = each.key
  security_group_id            = local.groups[each.value.to]
  referenced_security_group_id = local.groups[each.value.from]
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}

resource "aws_vpc_security_group_ingress_rule" "gateway" {
  description                  = "gateway-to-balancer"
  security_group_id            = local.groups.balancer
  referenced_security_group_id = var.gateway_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

# The registry keeps image layers in S3, which has no security group.
resource "aws_vpc_security_group_egress_rule" "images" {
  for_each          = toset(["api", "workers"])
  description       = "${each.key}-to-image-layers"
  security_group_id = local.groups[each.key]
  prefix_list_id    = aws_vpc_endpoint.images.prefix_list_id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
