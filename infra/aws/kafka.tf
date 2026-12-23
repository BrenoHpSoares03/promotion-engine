resource "aws_msk_configuration" "promotion" {
  name           = local.name
  kafka_versions = [local.kafka_version]
  # An event is confirmed once two of its three copies have it, so one broker can stop without losing any.
  server_properties = <<-PROPERTIES
    default.replication.factor=3
    min.insync.replicas=2
    unclean.leader.election.enable=false
    auto.create.topics.enable=false
  PROPERTIES
}

locals {
  kafka_version = "4.1.x.kraft" # The same as in the local environment.
}

# The migration task creates the topics, with three copies of each.
resource "aws_msk_cluster" "promotion" {
  cluster_name           = local.name
  kafka_version          = local.kafka_version
  number_of_broker_nodes = length(var.zones)

  configuration_info {
    arn      = aws_msk_configuration.promotion.arn
    revision = aws_msk_configuration.promotion.latest_revision
  }

  broker_node_group_info {
    instance_type   = "kafka.m7g.large"
    client_subnets  = [for subnet in aws_subnet.private : subnet.id]
    security_groups = [local.groups.kafka]
    storage_info {
      ebs_storage_info {
        volume_size = 100
      }
    }
  }

  encryption_info {
    encryption_at_rest_kms_key_arn = aws_kms_key.promotion.arn
    encryption_in_transit {
      client_broker = "TLS"
      in_cluster    = true
    }
  }

  # Only the workers' security group reaches the brokers. Signing in with AWS roles is the next step.
  client_authentication {
    unauthenticated = true
  }

  logging_info {
    broker_logs {
      cloudwatch_logs {
        enabled   = true
        log_group = aws_cloudwatch_log_group.promotion["kafka"].name
      }
    }
  }
}
