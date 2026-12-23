# Load test

Measured on December 23, 2026, with [k6](https://k6.io), on one virtual machine with 4 cores (Intel Xeon at 2.3 GHz) and
16 GB. It ran everything: k6, PostgreSQL, Redis, Kafka, 3 API processes with 5 threads each, and the background
processes. Another machine will give other numbers.

Requests arrive at a fixed rate. If the system is slow, they pile up, as real customers would. "Not sent" counts the
ones that k6 could not start because too many were waiting.

## Results

The store has 1,000 running campaigns. Each quote has 5 products.

| Test                              | Time    | Goal            | Half within | 95% within | 99% within | Not sent |
| --------------------------------- | ------: | --------------- | ----------: | ---------: | ---------: | -------: |
| 300 quotes per second             | 20 s    | 95% in 50 ms    | 1.7 ms      | 14 ms      | 71 ms      | 0        |
| 100 reservations per second       | 12 s    | 95% in 200 ms   | 10 ms       | 21 ms      | 52 ms      | 0        |

All requests of these two succeeded, and both goals were met.

**Flash sale.** 1,000 units, and 500 requests per second for 100 seconds:

| Strategy | Requests | Reserved | Told that it sold out | 95% within | Not sent |
| -------- | -------: | -------: | --------------------: | ---------: | -------: |
| Counter  | 49,379   | 1,000    | 48,379                | 1.5 s      | 622      |
| Rows     | 48,655   | 1,000    | 47,655                | 2.2 s      | 1,346    |

Exactly 1,000 were reserved, but 500 per second is more than this machine can answer. That is why the time is high.

[ADR 9](adr/0009-two-ways-to-count-units.md) compares the two strategies at other rates.

## What was slow at first

A reservation loaded every running campaign of the store to price one cart. At 100 per second, 95% took up to 1.13 s and
the processors were full. Now it reads only the offers of the products in the cart, through two indexes, and 95% take up
to 21 ms.

## Query plans

With a million redemptions and 1,000 campaigns, [these queries](../load/plans.sql) took less than 0.4 ms each and used an
index. [A test](../spec/database/plans_spec.rb) fails if one of them no longer has an index.

| Query                     | Index                                    | Time    |
| ------------------------- | ---------------------------------------- | ------: |
| Expired reservations      | `redemptions_to_expire`                  | 0.06 ms |
| A repeated request        | `redemptions_same_request_once`          | 0.11 ms |
| The offers of a cart      | `offers_by_sku` and `offers_by_category` | 0.34 ms |
| Events waiting for Kafka  | `outbox_events_waiting`                  | 0.03 ms |

There were no expired reservations or waiting events when this was measured.

99% of the updates of `limits` did not touch an index (19,782 of 20,027), because the counters are not in any index and
the table keeps free space in each page.

## Run it

```sh
WEB_CONCURRENCY=3 docker compose up --build --detach --wait api maintenance sidekiq publisher reporter
mkdir -p tmp/load
docker compose run --rm -T migrate bundle exec rails load:seed | tail -1 > tmp/load/seed.json
docker compose run --rm -e RATE=300 k6 run /load/quotes.js
docker compose run --rm -e SALE=counter_100000 -e RATE=100 k6 run /load/reservations.js
docker compose run --rm -e SALE=rows_1000 -e RATE=500 -e DURATION=100s k6 run /load/reservations.js
```

The quotes were measured before the fix above, which does not change them.
