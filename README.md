# promotion-engine

A Rails promotions engine that finds the best discount for a cart and never exceeds a promotion's limits, even under
heavy concurrency.

**Work in progress.** So far it has the discount calculation and a database that enforces the limits by itself. The API and
the screen come next.

## Run it without Docker

On Linux (x86_64), without administrator access:

```sh
bin/setup
bin/env bundle exec rspec packs/pricing/spec
bin/env bundle exec rspec
```

The first tests cover the discount calculation, which needs neither Rails nor the database.

`bin/setup` puts Ruby, PostgreSQL and the gems in `~/.local/share/promotion-engine`, about 2 GB, and starts a PostgreSQL
that only your user can reach. `bin/env` runs a command with those tools. `bin/services stop` stops the database.

With your own Ruby and PostgreSQL 18, set `PGHOST` and `PGUSER` and run `bundle install`, `bin/rails db:prepare` and
`bundle exec rspec`. That user has to be allowed to create databases and roles.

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
- A new kind of discount is [a new class](packs/pricing/lib/pricing/flash_price.rb) with one method.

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

## Decisions

1. [One application, in modules](docs/adr/0001-one-application-in-modules.md)
2. [PostgreSQL enforces the rules too](docs/adr/0002-rules-in-the-database-too.md)
3. [Development without Docker](docs/adr/0003-development-without-docker.md)
4. [The best offer for each product](docs/adr/0004-best-offer-per-product.md)
