# Plans the whole design against an imitation of AWS, so it needs no account and costs nothing.
mock_provider "aws" {
  override_during = plan
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_resource "aws_db_instance" {
    defaults = {
      endpoint           = "promotion.example:5432"
      master_user_secret = [{ secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:master" }]
    }
  }
  mock_resource "aws_elasticache_replication_group" {
    defaults = { primary_endpoint_address = "redis.example" }
  }
  mock_resource "aws_msk_cluster" {
    defaults = {
      arn                   = "arn:aws:kafka:us-east-1:123456789012:cluster/promotion/example"
      bootstrap_brokers_tls = "b-1:9094,b-2:9094,b-3:9094"
    }
  }
}

variables {
  image_tag                 = "0123abc"
  certificate_arn           = "arn:aws:acm:us-east-1:123456789012:certificate/example"
  gateway_security_group_id = "sg-gateway"
  alarm_topic_arn           = "arn:aws:sns:us-east-1:123456789012:alarms"
}

run "reservations_survive_the_loss_of_a_zone" {
  command = plan
  assert {
    condition     = aws_db_instance.promotion.multi_az
    error_message = "The database needs a synchronous copy in another zone."
  }
  assert {
    condition     = aws_db_instance.promotion.deletion_protection && !aws_db_instance.promotion.skip_final_snapshot
    error_message = "The database must be hard to delete, and leave a snapshot."
  }
  assert {
    condition     = strcontains(aws_msk_configuration.promotion.server_properties, "min.insync.replicas=2")
    error_message = "Kafka must confirm an event only when two brokers have it."
  }
  assert {
    condition     = local.environment.KAFKA_REPLICATION == 3
    error_message = "Every topic needs three copies."
  }
  assert {
    condition     = aws_elasticache_replication_group.promotion["queue"].automatic_failover_enabled
    error_message = "The queue needs a copy in another zone."
  }
}

run "the_queue_never_throws_jobs_away" {
  command = plan
  assert {
    condition = { for name, group in aws_elasticache_parameter_group.promotion : name => one(group.parameter).value } == {
      cache = "allkeys-lru", queue = "noeviction"
    }
    error_message = "Only the cache may throw things away."
  }
}

run "quotes_stay_up_without_the_database" {
  command = plan
  assert {
    condition     = aws_lb_target_group.api.health_check[0].path == "/health/live"
    error_message = "The balancer must not remove the API when PostgreSQL is down."
  }
}

run "an_alarm_rings_when_no_task_is_running" {
  command = plan
  assert {
    condition     = aws_cloudwatch_metric_alarm.promotion["api-down"].treat_missing_data == "breaching"
    error_message = "Without tasks there is no measurement, and that has to ring too."
  }
}

run "nothing_is_open_to_the_internet" {
  command = plan
  assert {
    condition     = aws_lb.api.internal && !aws_db_instance.promotion.publicly_accessible
    error_message = "The load balancer and the database must stay inside the network."
  }
  assert {
    condition = alltrue([
      for rule in aws_vpc_security_group_ingress_rule.conversation : rule.cidr_ipv4 == null && rule.cidr_ipv6 == null
    ])
    error_message = "Traffic must come from a known security group, never from a range of addresses."
  }
}

run "data_is_encrypted_at_rest_and_in_transit" {
  command = plan
  assert {
    condition     = aws_db_instance.promotion.storage_encrypted
    error_message = "The database must be encrypted."
  }
  assert {
    condition     = one([for p in aws_db_parameter_group.promotion.parameter : p.value if p.name == "rds.force_ssl"]) == "1"
    error_message = "The database must refuse connections without TLS."
  }
  assert {
    condition     = aws_msk_cluster.promotion.encryption_info[0].encryption_in_transit[0].client_broker == "TLS"
    error_message = "Kafka must refuse connections without TLS."
  }
  assert {
    condition     = alltrue([for store in aws_elasticache_replication_group.promotion : store.transit_encryption_enabled])
    error_message = "The cache and the queue must refuse connections without TLS."
  }
}

run "each_process_gets_only_its_own_secrets" {
  command = plan
  assert {
    condition = jsonencode({ for name, task in local.tasks : name => keys(task.secrets) }) == jsonencode({
      api         = ["ADMIN_PASSWORD", "DATABASE_URL", "SECRET_KEY_BASE"]
      maintenance = ["DATABASE_URL"]
      sidekiq     = ["DATABASE_URL"]
      publisher   = ["DATABASE_URL"]
      reporter    = ["DATABASE_URL"]
      monitor     = ["DATABASE_URL"]
      migrate     = ["PGPASSWORD", "ROLE_PASSWORDS"]
    })
    error_message = "A process received a secret that is not its own."
  }
  assert {
    condition     = alltrue([for task in aws_ecs_task_definition.promotion : task.task_role_arn == null])
    error_message = "The code needs no AWS permission."
  }
}

run "refuses_fewer_than_three_zones" {
  command = plan
  variables {
    zones = ["us-east-1a", "us-east-1b"]
  }
  expect_failures = [var.zones]
}
