# promotion-engine

A Rails promotions engine that finds the best discount for a cart and never exceeds a promotion's limits, even under
heavy concurrency.

Stores send a cart and get the lowest price, with the reason for each discount. When the customer goes to pay, the engine
holds the units, the budget and the coupon for 10 minutes. In a load test, 49,379 requests for 1,000 units reserved
exactly 1,000.

![The dashboard during a flash sale](docs/images/dashboard.png)

It is a personal project with invented data, in Ruby 4.0, Rails 8.1, PostgreSQL 18, Redis 8, Kafka 4.1, Sidekiq, Hotwire
and Terraform.

```mermaid
flowchart LR
  store[Store] --> api[API and screen]
  api --> db[(PostgreSQL)]
  api <--> cache[(Redis: cache)]
  api --> queue[(Redis: queue)] --> sidekiq[Sidekiq: coupons] --> db
  maintenance[Maintenance: expirations] <--> db
  db --> publisher[Publisher] --> kafka[[Kafka]] --> reporter[Reporter] --> db
  db --> monitor[Monitor: compares limits] --> grafana[Prometheus and Grafana]
```

## Run it

```sh
docker compose up --build --detach --wait api maintenance sidekiq publisher reporter monitor grafana
key=$(docker compose run --rm migrate bundle exec rails "stores:create[My shop]")
curl localhost:3000/v1/quotes -H "Authorization: Bearer $key" -H "Content-Type: application/json" \
  -d '{"currency": "USD", "lines": [{"sku": "shirt", "unit_price": 5000, "quantity": 2}]}'
```

- **API:** [docs/openapi.yml](docs/openapi.yml) describes every request, and the application checks requests against that
  same file.
- **Screen:** `localhost:3000`, with the user `admin` and the password `admin`.
- **Dashboard and alarms:** `localhost:3001`.

[Without Docker](docs/development.md), one script prepares everything for a user without administrator access. The
API, the background work, the publisher, the reporter and the monitor have [separate database users](db/permissions.sql).

## Good practices, and where to see them

| Practice | How it is used here | Code | Proof |
| --- | --- | --- | --- |
| Modular monolith | One application in modules. Packwerk refuses a dependency that is not declared | [ADR 1](docs/adr/0001-one-application-in-modules.md) | [CI](.github/workflows/ci.yml) |
| Functional core | Prices are calculated in plain Ruby, without Rails or a database | [pricing](packs/pricing/lib/pricing) | [Its own specs](packs/pricing/spec), with every line and branch covered |
| SOLID | Small classes with one job. A new discount is a new class, and the two ways to count answer the same calls | [discounts](packs/pricing/lib/pricing/percent_off.rb), [strategies](packs/redemptions/lib/redemptions/limits.rb) | [discounts](packs/pricing/spec/discounts_spec.rb), [concurrency](spec/redemptions/concurrency_spec.rb) |
| CAP theorem | Reservations choose consistency, and stop without PostgreSQL. Quotes choose availability, and say when they are an estimate | [ADR 5](docs/adr/0005-quotes-prefer-to-answer.md) | [quotes](spec/requests/quotes_spec.rb), [failures](e2e/failures_spec.rb) |
| Transactions | A reservation, what it uses and its event are saved together or not at all. Reads happen before, so locks are short | [reserve](packs/redemptions/lib/redemptions/reserve.rb) | [concurrency](spec/redemptions/concurrency_spec.rb) |
| Race conditions | One statement checks and updates each limit. Locks are always taken in the same order | [counters](packs/redemptions/lib/redemptions/counters.rb) | [concurrency](spec/redemptions/concurrency_spec.rb) |
| Rows without waiting | `FOR UPDATE SKIP LOCKED` lets many processes share the work | [unit rows](packs/redemptions/lib/redemptions/unit_rows.rb), [expire](packs/redemptions/lib/redemptions/expire.rb) | [expiration](spec/requests/expiration_spec.rb) |
| Idempotency | A repeated request gets the first answer | [reserve](packs/redemptions/lib/redemptions/reserve.rb) | [redemptions](spec/requests/redemptions_spec.rb) |
| Rules in the database | Constraints, triggers and unique indexes hold even if the code is wrong | [ADR 2](docs/adr/0002-rules-in-the-database-too.md) | [database specs](spec/database) |
| Optimised queries | Partial indexes and no query inside a loop. One fix took 95% of the reservations from 1.13 s to 21 ms | [query plans](docs/load-test.md#query-plans) | [plans](spec/database/plans_spec.rb) |
| Cache | An old value is used while one caller loads the new one, so a crowd does not reach the database | [stale cache](packs/platform/lib/stale_cache.rb) | [stale cache](spec/platform/stale_cache_spec.rb) |
| Transactional outbox | No event is lost between PostgreSQL and Kafka | [outbox](packs/events/lib/events/outbox.rb) | [kafka](spec/reporting/kafka_spec.rb) |
| Idempotent consumer | An event that arrives twice counts once. An unreadable one goes to a dead-letter topic | [consumer](packs/reporting/lib/reporting/events_consumer.rb) | [reports](spec/reporting/campaign_stats_spec.rb), [kafka](spec/reporting/kafka_spec.rb) |
| Jobs that resume | A batch of a million coupons continued after its process was killed, without repeating a code | [ADR 7](docs/adr/0007-background-work-is-in-the-database.md) | [batches](spec/campaigns/coupon_batches_spec.rb) |
| Least privilege | Five database users, and each one can do only the work of its processes | [permissions](db/permissions.sql) | [permissions](spec/database/permissions_spec.rb) |
| Contract first | Requests are checked against the published OpenAPI file | [openapi.yml](docs/openapi.yml), [contract](app/lib/api_contract.rb) | [campaigns](spec/requests/campaigns_spec.rb) |
| Observability | Another process compares limits with reservations. Logs are JSON, and the request id reaches the event | [monitoring](packs/monitoring/lib/monitoring.rb), [alarms](observability/grafana/alerting/rules.yaml) | [monitoring](spec/monitoring/monitoring_spec.rb), [an alarm rings](e2e/failures_spec.rb) |
| Infrastructure as code | Terraform creates the local system in CI. A design for AWS is tested, but was never deployed | [infra](infra), [ADR 11](docs/adr/0011-terraform-for-two-places.md) | [design](infra/aws/tests/design.tftest.hcl) |
| Test levels | Pure units, database, simultaneous requests, containers that stop, a browser, and load | [spec](spec), [e2e](e2e), [load](load) | [CI](.github/workflows/ci.yml), except load |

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

## The screen

The screen creates and publishes
campaigns, shows their limits as they change, and explains the price of any cart.

![A campaign with its limits and the reservations of the last hour](docs/images/campaign.png)

The page asks for the numbers every two seconds, only while someone is looking at it. That needs no open connection for
each viewer.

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
| A counter, changed by hand | An alarm rings until it is repaired                                                  |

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
10. [A separate process checks the numbers](docs/adr/0010-numbers-from-a-separate-process.md)
11. [Terraform describes a computer and AWS](docs/adr/0011-terraform-for-two-places.md)

## What is missing

- The AWS design was never deployed, and its connections with TLS were never tried.
- The load test ran on one computer, together with everything it measured. It is not the limit of the design.
- The screen has one user and password. A real product needs a user for each person, and a record of who changed what.
- The check of the limits reads every reservation. With many millions, it should read a copy of the database.
- Nothing limits how many requests a store sends, or how many times someone tries the password of the screen. A gateway in
  front of the API has to do it.
- Each campaign has one currency, and taxes and shipping are not calculated.

## License

[MIT](LICENSE)
