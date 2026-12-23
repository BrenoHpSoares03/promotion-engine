# Development without Docker

On Linux (x86_64), without administrator access:

```sh
bin/setup
bin/env bundle exec rspec packs/pricing/spec
bin/env bundle exec rspec
```

The first tests cover the discount calculation, which needs neither Rails nor the database.

`bin/setup` puts Ruby, PostgreSQL, Redis, Kafka and the gems in `~/.local/share/promotion-engine`, about 3.5 GB, and starts servers
that only your user can reach. `bin/env` runs a command with those tools. `bin/services stop` stops the servers.

With your own Ruby, PostgreSQL 18, Redis 8 and Kafka 4, set `PGHOST`, `PGUSER`, `CACHE_REDIS_URL`,
`QUEUE_REDIS_URL` and `KAFKA_BROKERS`, and run `bundle install`, `bin/rails db:prepare` and
`bundle exec rspec`. That user has to be allowed to create databases and roles.

## Start it

```sh
key=$(bin/env bin/rails "stores:create[My shop]")
bin/env bin/rails server
```

Set `ADMIN_USER` and `ADMIN_PASSWORD` before starting the server to use the screen. Five more processes do the work in
the background:

```sh
bin/env bin/rails processes:maintenance   # expires reservations, and resumes stopped batches
bin/env bundle exec sidekiq               # creates coupons in batches
bin/env bin/rails processes:publisher     # sends events to Kafka
bin/env bundle exec karafka server        # reads the events and counts them for the reports
bin/env bin/rails processes:monitor       # checks the limits, and shows the numbers on port 9464
```
