# The whole system on this computer. `docker compose up` starts the same containers without Terraform.

provider "docker" {}

locals {
  root = abspath("${path.module}/../..")
  # Local only, so the password of each user is its name.
  users        = ["promotion_api", "promotion_worker", "promotion_publisher", "promotion_reporter", "promotion_monitor"]
  database_url = { for user in local.users : user => "postgres://${user}:${user}@postgres/promotion_engine" }

  environment = {
    TLS             = "false"
    HOLD_SECONDS    = var.hold_seconds
    CACHE_REDIS_URL = "redis://cache:6379/0"
    QUEUE_REDIS_URL = "redis://queue:6379/0"
    KAFKA_BROKERS   = "kafka:19092"
  }

  redis = {
    # May lose anything at any time.
    cache = "--save '' --maxmemory 64mb --maxmemory-policy allkeys-lru"
    # Holds jobs, so it writes them to disk and never throws any away.
    queue = "--appendonly yes --maxmemory 64mb --maxmemory-policy noeviction"
  }

  services = {
    maintenance = { user = "promotion_worker", command = ["rails", "processes:maintenance"] }
    sidekiq     = { user = "promotion_worker", command = ["sidekiq", "--concurrency", "2"] }
    publisher   = { user = "promotion_publisher", command = ["rails", "processes:publisher"] }
    reporter    = { user = "promotion_reporter", command = ["karafka", "server"] }
    monitor     = { user = "promotion_monitor", command = ["rails", "processes:monitor"] }
  }
}

resource "docker_network" "promotion" {
  name = "promotion"
}

resource "docker_volume" "data" {
  for_each = toset(["postgres", "queue", "kafka"])
  name     = "promotion-${each.key}"
}

resource "docker_image" "public" {
  for_each = {
    postgres   = "postgres:18-alpine"
    redis      = "redis:8-alpine"
    kafka      = "apache/kafka:4.1.1"
    prometheus = "prom/prometheus:v3.17.0"
    grafana    = "grafana/grafana:13.4.1"
  }
  name         = each.value
  keep_locally = true
}

resource "docker_image" "promotion" {
  count = var.image == null ? 1 : 0
  name  = "promotion-engine:local"
  build {
    context = local.root
  }
  triggers = {
    sources = sha256(join("", [
      for file in setunion(
        fileset(local.root, "{app,config,db,lib,packs,public}/**"),
        fileset(local.root, "{Dockerfile,.dockerignore,.ruby-version,Gemfile.lock,Rakefile,config.ru,karafka.rb}"),
        ["docs/openapi.yml"],
      ) : filesha256("${local.root}/${file}")
    ]))
  }
}

locals {
  image = coalesce(var.image, one(docker_image.promotion[*].image_id))
}

resource "docker_container" "postgres" {
  name  = "promotion-postgres"
  image = docker_image.public["postgres"].image_id
  env   = ["POSTGRES_USER=promotion", "POSTGRES_PASSWORD=promotion", "POSTGRES_DB=promotion_engine"]
  wait  = true
  healthcheck {
    # Over TCP, because the image also starts a temporary server on the socket while it sets up.
    test     = ["CMD", "pg_isready", "-h", "127.0.0.1", "-U", "promotion"]
    interval = "2s"
    retries  = 15
  }
  volumes {
    volume_name    = docker_volume.data["postgres"].name
    container_path = "/var/lib/postgresql"
  }
  networks_advanced {
    name    = docker_network.promotion.name
    aliases = ["postgres"]
  }
}

resource "docker_container" "kafka" {
  name  = "promotion-kafka"
  image = docker_image.public["kafka"].image_id
  env = [
    "KAFKA_NODE_ID=1",
    "KAFKA_PROCESS_ROLES=broker,controller",
    "KAFKA_CONTROLLER_QUORUM_VOTERS=1@localhost:9093",
    "KAFKA_CONTROLLER_LISTENER_NAMES=CONTROLLER",
    "KAFKA_LISTENERS=INTERNAL://:19092,CONTROLLER://:9093",
    "KAFKA_ADVERTISED_LISTENERS=INTERNAL://kafka:19092",
    "KAFKA_LISTENER_SECURITY_PROTOCOL_MAP=INTERNAL:PLAINTEXT,CONTROLLER:PLAINTEXT",
    "KAFKA_INTER_BROKER_LISTENER_NAME=INTERNAL",
    "KAFKA_OFFSETS_TOPIC_REPLICATION_FACTOR=1",
    "KAFKA_GROUP_INITIAL_REBALANCE_DELAY_MS=0",
    "KAFKA_HEAP_OPTS=-Xmx384m",
    "KAFKA_AUTO_CREATE_TOPICS_ENABLE=false",
    "KAFKA_LOG_DIRS=/var/lib/kafka/data",
  ]
  wait = true
  healthcheck {
    test     = ["CMD-SHELL", "/opt/kafka/bin/kafka-broker-api-versions.sh --bootstrap-server localhost:19092 >/dev/null"]
    interval = "5s"
    timeout  = "10s"
    retries  = 12
  }
  volumes {
    volume_name    = docker_volume.data["kafka"].name
    container_path = "/var/lib/kafka/data"
  }
  networks_advanced {
    name    = docker_network.promotion.name
    aliases = ["kafka"]
  }
}

resource "docker_container" "redis" {
  for_each = local.redis
  name     = "promotion-${each.key}"
  image    = docker_image.public["redis"].image_id
  command  = ["sh", "-c", "exec redis-server ${each.value}"]
  dynamic "volumes" {
    for_each = each.key == "queue" ? [docker_volume.data["queue"].name] : []
    content {
      volume_name    = volumes.value
      container_path = "/data"
    }
  }
  networks_advanced {
    name    = docker_network.promotion.name
    aliases = [each.key]
  }
}

# Runs once and stops. `attach` makes Terraform wait for it. The only one that uses the owner of the tables.
resource "docker_container" "migrate" {
  name     = "promotion-migrate"
  image    = local.image
  command  = ["sh", "-c", "bundle exec rails db:migrate db:role_passwords && bundle exec karafka topics migrate"]
  attach   = true
  must_run = false
  env = [
    "DATABASE_URL=postgres://promotion:promotion@postgres/promotion_engine",
    "ROLE_PASSWORDS=${jsonencode({ for user in local.users : user => user })}",
    "KAFKA_BROKERS=${local.environment.KAFKA_BROKERS}",
    "SECRET_KEY_BASE_DUMMY=1",
  ]
  networks_advanced {
    name = docker_network.promotion.name
  }
  lifecycle {
    postcondition {
      condition     = self.exit_code == 0
      error_message = "The migration failed. Read `docker logs promotion-migrate`."
    }
  }
  depends_on = [docker_container.postgres, docker_container.kafka]
}

resource "docker_container" "api" {
  name  = "promotion-api"
  image = local.image
  init  = true
  wait  = true
  # The code cannot be changed while it runs. Only temporary files can be written.
  read_only = true
  tmpfs     = { "/tmp" = "", "/app/tmp" = "uid=1000" }
  env = [for name, value in merge(local.environment, {
    DATABASE_URL    = local.database_url.promotion_api
    METRICS_DIR     = "/tmp/metrics"
    WEB_CONCURRENCY = 2
    ADMIN_USER      = "admin"
    ADMIN_PASSWORD  = "admin"
    # Not a secret, because this only runs on your own computer.
    SECRET_KEY_BASE = "local-only-local-only-local-only-local-only"
  }) : "${name}=${value}"]
  healthcheck {
    test     = ["CMD", "curl", "--fail", "--silent", "http://127.0.0.1:3000/health/ready"]
    interval = "3s"
    retries  = 20
  }
  ports {
    ip       = "127.0.0.1"
    internal = 3000
    external = var.api_port
  }
  networks_advanced {
    name    = docker_network.promotion.name
    aliases = ["api"]
  }
  depends_on = [docker_container.migrate, docker_container.redis]
}

resource "docker_container" "service" {
  for_each = local.services
  name     = "promotion-${each.key}"
  image    = local.image
  init     = true
  restart  = "on-failure"
  # The code cannot be changed while it runs. Only temporary files can be written.
  read_only = true
  tmpfs     = { "/tmp" = "", "/app/tmp" = "uid=1000" }
  command   = concat(["bundle", "exec"], each.value.command)
  env = [for name, value in merge(local.environment, {
    DATABASE_URL = local.database_url[each.value.user]
    # Only the API signs anything.
    SECRET_KEY_BASE_DUMMY = 1
  }) : "${name}=${value}"]
  networks_advanced {
    name    = docker_network.promotion.name
    aliases = [each.key]
  }
  depends_on = [docker_container.migrate, docker_container.redis]
}

resource "docker_container" "prometheus" {
  name  = "promotion-prometheus"
  image = docker_image.public["prometheus"].image_id
  volumes {
    host_path      = "${local.root}/observability/prometheus.yaml"
    container_path = "/etc/prometheus/prometheus.yml"
    read_only      = true
  }
  networks_advanced {
    name    = docker_network.promotion.name
    aliases = ["prometheus"]
  }
}

resource "docker_container" "grafana" {
  name  = "promotion-grafana"
  image = docker_image.public["grafana"].image_id
  env = [
    "GF_AUTH_ANONYMOUS_ENABLED=true",
    "GF_ANALYTICS_REPORTING_ENABLED=false",
    "GF_ANALYTICS_CHECK_FOR_UPDATES=false",
    "GF_PLUGINS_PREINSTALL_DISABLED=true",
    "GF_DASHBOARDS_DEFAULT_HOME_DASHBOARD_PATH=/etc/grafana/provisioning/dashboards/promotions.json",
  ]
  volumes {
    host_path      = "${local.root}/observability/grafana"
    container_path = "/etc/grafana/provisioning"
    read_only      = true
  }
  ports {
    ip       = "127.0.0.1"
    internal = 3000
    external = var.grafana_port
  }
  networks_advanced {
    name = docker_network.promotion.name
  }
}
