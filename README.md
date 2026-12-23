# promotion-engine

A Rails promotions engine that finds the best discount for a cart and never exceeds a promotion's limits, even under
heavy concurrency.

**Work in progress.** So far it has campaigns, and an API that prices a cart and reserves its promotions, reports and a screen.
Monitoring comes next.

## Run it with Docker

```sh
docker compose up --build --detach --wait api maintenance sidekiq publisher reporter
key=$(docker compose run --rm migrate bundle exec rails "stores:create[My shop]")
```

The screen is at `localhost:3000`, with the user `admin` and the password `admin`. Each process has
[its own database user](db/permissions.sql), which can do only what that process needs.

## Run it without Docker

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

## Use the API

```sh
key=$(bin/env bin/rails "stores:create[My shop]")
bin/env bin/rails server
curl localhost:3000/v1/quotes -H "Authorization: Bearer $key" -H "Content-Type: application/json" \
  -d '{"currency": "USD", "lines": [{"sku": "shirt", "unit_price": 5000, "quantity": 2}]}'
```

[docs/openapi.yml](docs/openapi.yml) describes every request, and the application checks requests against that same file.

Four more processes do the work in the background:

```sh
bin/env bin/rails processes:maintenance   # expires reservations, and resumes stopped batches
bin/env bundle exec sidekiq               # creates coupons in batches
bin/env bin/rails processes:publisher     # sends events to Kafka
bin/env bundle exec karafka server        # reads the events and counts them for the reports
```

## The screen

Set `ADMIN_USER` and `ADMIN_PASSWORD` before starting the server, and open `localhost:3000`. It creates and publishes
campaigns, shows their limits as they change, and explains the price of any cart.

![A campaign with its limits and the reservations of the last hour](docs/images/campaign.png)

The page asks for the numbers every two seconds, only while someone is looking at it. That needs no open connection for
each viewer.

## How a cart is priced

Each product gets the offer that takes the most off, and then one coupon applies to what is left.

| Step                                  | Discount |    Total |
| ------------------------------------- | -------: | -------: |
| Two shirts at $50, sneakers at $200   |          |  $300.00 |
| 20% off shirts                        |   $20.00 |  $280.00 |
| Sneakers at a flash price of $150     |   $50.00 |  $230.00 |
| Coupon for 10% off the cart           |   $23.00 |  $207.00 |

This always gives the lowest total, [without trying every combination](docs/adr/0004-best-offer-per-product.md).
[A test](packs/pricing/spec/properties_spec.rb) compares it with a full search on 5,000 random carts in each run.

- Amounts are whole cents, never floating point.
- The coupon is divided between the products, and the parts add up to exactly the coupon.
- The answer says why each offer or coupon was left out.
- Without Redis, quotes come from PostgreSQL. Without PostgreSQL, they come from Redis and
  [say that they are an estimate](docs/adr/0005-quotes-prefer-to-answer.md).
- A new kind of discount is [a new class](packs/pricing/lib/pricing/flash_price.rb) with one method.

## How a promotion is reserved

When the customer goes to pay, the store reserves the cart with the total that the customer saw. The reservation holds
every unit, budget and coupon for 10 minutes, or [nothing at all](docs/adr/0006-how-a-reservation-counts.md).

| Situation                                             | What happens                                                      |
| ----------------------------------------------------- | ----------------------------------------------------------------- |
| 100 requests want 10 units                            | Exactly 10 get one                                                |
| The same request arrives 25 times                     | One reservation, and the same answer for all                      |
| A customer opens many tabs                            | The limit of uses per customer holds                              |
| Two carts have the same products in opposite orders   | Limits are always locked in the same order, so there is no deadlock |
| A payment and a cancellation arrive together          | The first one wins, and the second is told so                     |
| The price changed since the quote                     | Refused, with the new price                                       |
| The payment arrives after the reservation expired     | Confirmed if there is still room                                  |
| The connection drops in the middle                    | Nothing is left behind                                            |
| Nobody pays in 10 minutes                             | Everything goes back, once, even with many processes expiring     |

Units can be counted by two strategies, and both pass the same tests. One is a counter. The other has a row for each unit,
so customers do not wait for each other. [ADR 9](docs/adr/0009-two-ways-to-count-units.md) compares them.

[These tests](spec/redemptions/concurrency_spec.rb) and [these](spec/requests/expiration_spec.rb) use up to 25 connections at once.

## Events and reports

Each reservation, confirmation, release and expiration writes [an event](docs/adr/0008-events-through-an-outbox.md) in the
same transaction. If Kafka is down, purchases go on and the events wait. If an event arrives twice, the report
[counts it once](spec/reporting/campaign_stats_spec.rb).

## What the database refuses

| Situation                                                    | Defence                                                    | Test                                             |
| ------------------------------------------------------------ | ---------------------------------------------------------- | ------------------------------------------------ |
| A promotion is used more than its limit allows               | `reserved + confirmed <= max`, checked on every write      | [redemptions](spec/database/redemptions_spec.rb) |
| Two buyers take the last unit                                | One statement checks and updates the limit                 | [concurrency](spec/database/concurrency_spec.rb) |
| Someone edits a published campaign                           | Triggers. A change is a new version                        | [campaigns](spec/database/campaigns_spec.rb)     |
| An offer is added while its campaign is being published      | The change and the publication wait for each other         | [concurrency](spec/database/concurrency_spec.rb) |
| A single-use coupon is used twice                            | A unique index over the active claims                      | [redemptions](spec/database/redemptions_spec.rb) |
| The same request creates two redemptions                     | A unique idempotency key per store                         | [redemptions](spec/database/redemptions_spec.rb) |
| The application rewrites a price or its history              | A database role [without that permission](db/permissions.sql) | [permissions](spec/database/permissions_spec.rb) |

## When something fails

[These tests](e2e/failures_spec.rb) stop the real containers in the middle of the work.

| What fails                | What happens                                                                          |
| ------------------------- | ------------------------------------------------------------------------------------- |
| Kafka                     | Purchases go on. The events arrive when it comes back                                 |
| The Redis of the cache    | Quotes come from PostgreSQL                                                           |
| PostgreSQL                | Quotes become estimates, and a reservation gets 503. The same request works later     |
| The API, killed           | No reservation is half done. Repeating every request gives one reservation for each   |
| The background processes  | Expirations and events continue from where they were                                  |

To run them, set `HOLD_SECONDS=15`, start the containers and use `bundle exec rspec e2e`. They need Chrome.

## Under load

On a computer with 4 virtual cores, which also ran the load test and the databases:

| Test                                             | Result                                                 |
| ------------------------------------------------ | ------------------------------------------------------ |
| 300 quotes per second, with 1,000 campaigns      | 95% within 14 ms                                       |
| 100 reservations per second of the same product  | 95% within 21 ms                                       |
| 49,379 requests for 1,000 units in 100 seconds   | Exactly 1,000 reserved, and 95% answered within 1.5 s  |

[How it was measured](docs/load-test.md), including what was slow at first.

## Decisions

1. [One application, in modules](docs/adr/0001-one-application-in-modules.md)
2. [PostgreSQL enforces the rules too](docs/adr/0002-rules-in-the-database-too.md)
3. [Development without Docker](docs/adr/0003-development-without-docker.md)
4. [The best offer for each product](docs/adr/0004-best-offer-per-product.md)
5. [Quotes prefer to answer, reservations prefer to be right](docs/adr/0005-quotes-prefer-to-answer.md)
6. [How a reservation counts](docs/adr/0006-how-a-reservation-counts.md)
7. [What is left to do is in the database](docs/adr/0007-background-work-is-in-the-database.md)
8. [Events go through an outbox](docs/adr/0008-events-through-an-outbox.md)
9. [Two ways to count units](docs/adr/0009-two-ways-to-count-units.md)
