# promotion-engine

A Rails promotions engine that finds the best discount for a cart and never exceeds a promotion's limits, even under
heavy concurrency.

**Work in progress.** So far it has the database and the rules that the database enforces by itself. The discount
calculation, the API and the screen come next.

## Run it without Docker

On Linux (x86_64), without administrator access:

```sh
bin/setup
bin/env bundle exec rspec
```

`bin/setup` puts Ruby, PostgreSQL and the gems in `~/.local/share/promotion-engine`, about 2 GB, and starts a PostgreSQL
that only your user can reach. `bin/env` runs a command with those tools. `bin/services stop` stops the database.

With your own Ruby and PostgreSQL 18, set `PGHOST` and `PGUSER` and run `bundle install`, `bin/rails db:prepare` and
`bundle exec rspec`. That user has to be allowed to create databases and roles.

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
