locals {
  database_url = { for user, secret in aws_secretsmanager_secret.database_url : user => secret.arn }
  master       = aws_db_instance.promotion.master_user_secret[0].secret_arn
  environment = {
    CACHE_REDIS_URL   = local.redis_url.cache
    QUEUE_REDIS_URL   = local.redis_url.queue
    KAFKA_BROKERS     = aws_msk_cluster.promotion.bootstrap_brokers_tls
    KAFKA_TLS         = "true"
    KAFKA_REPLICATION = length(var.zones)
  }
  # Only the API signs anything.
  without_key = { SECRET_KEY_BASE_DUMMY = "1" }

  # Every process runs the same image. Each one gets only the secrets listed here.
  tasks = {
    api = {
      count   = 2, cpu = 1024, memory = 2048
      command = ["puma", "--config", "config/puma.rb"]
      env     = { WEB_CONCURRENCY = 2, ADMIN_USER = "admin" }
      secrets = {
        DATABASE_URL    = local.database_url.promotion_api
        SECRET_KEY_BASE = aws_secretsmanager_secret.api["secret-key-base"].arn
        ADMIN_PASSWORD  = aws_secretsmanager_secret.api["admin-password"].arn
      }
    }
    # Two of these can work side by side, because each one skips the rows that the other has.
    maintenance = {
      count   = 2, cpu = 256, memory = 1024, env = local.without_key
      command = ["rails", "processes:maintenance"]
      secrets = { DATABASE_URL = local.database_url.promotion_worker }
    }
    sidekiq = {
      count   = 2, cpu = 512, memory = 1024, env = local.without_key
      command = ["sidekiq", "--concurrency", "2"]
      secrets = { DATABASE_URL = local.database_url.promotion_worker }
    }
    # One, so that the events of a reservation leave in order.
    publisher = {
      count   = 1, cpu = 256, memory = 1024, env = local.without_key
      command = ["rails", "processes:publisher"]
      secrets = { DATABASE_URL = local.database_url.promotion_publisher }
    }
    reporter = {
      count   = 2, cpu = 256, memory = 1024, env = local.without_key
      command = ["karafka", "server"]
      secrets = { DATABASE_URL = local.database_url.promotion_reporter }
    }
    monitor = {
      count   = 1, cpu = 256, memory = 1024, env = local.without_key
      command = ["rails", "processes:monitor"]
      secrets = { DATABASE_URL = local.database_url.promotion_monitor }
    }
    # Not a service. The deployment runs this task and waits for it before it updates the others.
    migrate = {
      count   = 0, cpu = 512, memory = 1024
      command = ["sh", "-c", "rails db:migrate db:role_passwords && karafka topics migrate"]
      env = merge(local.without_key, {
        DATABASE_URL = "postgres://promotion@${aws_db_instance.promotion.endpoint}/${aws_db_instance.promotion.db_name}?${local.database_tls}"
      })
      secrets = {
        PGPASSWORD     = "${local.master}:password::"
        ROLE_PASSWORDS = aws_secretsmanager_secret.role_passwords.arn
      }
    }
  }
  writable = { tmp = "/tmp", app-tmp = "/app/tmp" }
  services = { for name, task in local.tasks : name => task if task.count > 0 }
}

resource "aws_ecr_repository" "promotion" {
  name                 = "promotion-engine"
  image_tag_mutability = "IMMUTABLE"
  image_scanning_configuration {
    scan_on_push = true
  }
  encryption_configuration {
    encryption_type = "KMS"
    kms_key         = aws_kms_key.promotion.arn
  }
}

resource "aws_cloudwatch_log_group" "promotion" {
  for_each          = toset(concat(keys(local.tasks), ["kafka", "network"]))
  name              = "/promotion/${each.key}"
  retention_in_days = 365
  kms_key_id        = aws_kms_key.promotion.arn
}

resource "aws_ecs_cluster" "promotion" {
  name = local.name
  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_ecs_task_definition" "promotion" {
  for_each                 = local.tasks
  family                   = "${local.name}-${each.key}"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = each.value.cpu
  memory                   = each.value.memory
  execution_role_arn       = aws_iam_role.execution[each.key].arn

  dynamic "volume" {
    for_each = local.writable
    content {
      name = volume.key
    }
  }

  container_definitions = jsonencode([{
    name                   = each.key
    image                  = "${aws_ecr_repository.promotion.repository_url}:${var.image_tag}"
    command                = concat(["bundle", "exec"], each.value.command)
    essential              = true
    readonlyRootFilesystem = true
    user                   = "1000"
    linuxParameters        = { initProcessEnabled = true }
    portMappings           = each.key == "api" ? [{ containerPort = 3000 }] : []
    # The code cannot be changed while it runs. Only temporary files can be written.
    mountPoints = [for name, path in local.writable : { sourceVolume = name, containerPath = path }]
    environment = [for name, value in merge(local.environment, each.value.env) : { name = name, value = tostring(value) }]
    secrets     = [for name, arn in each.value.secrets : { name = name, valueFrom = arn }]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.promotion[each.key].name
        awslogs-region        = var.region
        awslogs-stream-prefix = each.key
      }
    }
  }])
}

resource "aws_ecs_service" "api" {
  name            = "api"
  cluster         = aws_ecs_cluster.promotion.id
  task_definition = aws_ecs_task_definition.promotion["api"].arn
  launch_type     = "FARGATE"
  desired_count   = local.tasks.api.count

  # A version that does not start is replaced by the one before it.
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  network_configuration {
    subnets         = [for subnet in aws_subnet.private : subnet.id]
    security_groups = [local.groups.api]
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.api.arn
    container_name   = "api"
    container_port   = 3000
  }

  lifecycle {
    # Autoscaling decides this after the first deployment.
    ignore_changes = [desired_count]
  }
}

resource "aws_ecs_service" "workers" {
  for_each        = { for name, task in local.services : name => task if name != "api" }
  name            = each.key
  cluster         = aws_ecs_cluster.promotion.id
  task_definition = aws_ecs_task_definition.promotion[each.key].arn
  launch_type     = "FARGATE"
  desired_count   = each.value.count

  # A version that does not start is replaced by the one before it.
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  network_configuration {
    subnets         = [for subnet in aws_subnet.private : subnet.id]
    security_groups = [local.groups.workers]
  }
}

resource "aws_appautoscaling_target" "api" {
  service_namespace  = "ecs"
  scalable_dimension = "ecs:service:DesiredCount"
  resource_id        = "service/${aws_ecs_cluster.promotion.name}/${aws_ecs_service.api.name}"
  min_capacity       = local.tasks.api.count
  # Each task holds up to 10 database connections. In the load test, the database was the limit before the API was.
  max_capacity = 6
}

resource "aws_appautoscaling_policy" "api" {
  name               = "cpu"
  policy_type        = "TargetTrackingScaling"
  service_namespace  = aws_appautoscaling_target.api.service_namespace
  scalable_dimension = aws_appautoscaling_target.api.scalable_dimension
  resource_id        = aws_appautoscaling_target.api.resource_id
  target_tracking_scaling_policy_configuration {
    target_value = 60
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
  }
}
