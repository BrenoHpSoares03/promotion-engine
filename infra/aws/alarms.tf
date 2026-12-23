# These watch AWS itself. The alarms about limits and events live in observability/, and would need a Prometheus and
# a Grafana that this design does not include.
locals {
  alarms = {
    database-storage = {
      metric  = "FreeStorageSpace", namespace = "AWS/RDS", statistic = "Minimum"
      compare = "LessThanThreshold", threshold = 10 * pow(1024, 3)
      of      = { DBInstanceIdentifier = aws_db_instance.promotion.identifier }
    }
    database-cpu = {
      metric  = "CPUUtilization", namespace = "AWS/RDS", statistic = "Average"
      compare = "GreaterThanThreshold", threshold = 80
      of      = { DBInstanceIdentifier = aws_db_instance.promotion.identifier }
    }
    api-errors = {
      metric  = "HTTPCode_Target_5XX_Count", namespace = "AWS/ApplicationELB", statistic = "Sum"
      compare = "GreaterThanThreshold", threshold = 10
      of      = { LoadBalancer = aws_lb.api.arn_suffix }
    }
    queue-memory = {
      metric  = "DatabaseMemoryUsagePercentage", namespace = "AWS/ElastiCache", statistic = "Maximum"
      compare = "GreaterThanThreshold", threshold = 80
      of      = { ReplicationGroupId = aws_elasticache_replication_group.promotion["queue"].id }
    }
    kafka-partitions = {
      metric  = "OfflinePartitionsCount", namespace = "AWS/Kafka", statistic = "Maximum"
      compare = "GreaterThanThreshold", threshold = 0
      of      = { "Cluster Name" = aws_msk_cluster.promotion.cluster_name }
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "promotion" {
  for_each            = local.alarms
  alarm_name          = "${local.name}-${each.key}"
  namespace           = each.value.namespace
  metric_name         = each.value.metric
  dimensions          = each.value.of
  statistic           = each.value.statistic
  comparison_operator = each.value.compare
  threshold           = each.value.threshold
  period              = 60
  evaluation_periods  = 3
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alarm_topic_arn]
}
