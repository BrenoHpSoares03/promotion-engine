# The queue has its own Redis, because the one for the cache may throw anything away.
queue = { url: ENV.fetch("QUEUE_REDIS_URL", "redis://127.0.0.1:6380/0") }

Sidekiq.configure_client { it.redis = queue.merge(timeout: 1) }
Sidekiq.configure_server { it.redis = queue }
