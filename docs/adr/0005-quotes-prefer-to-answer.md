# 5. Quotes prefer to answer, reservations prefer to be right

**Status:** accepted

## Context

A store asks for a price on almost every page, and reserves only when the customer buys. When PostgreSQL cannot be
reached, the CAP theorem leaves two choices: refuse, or answer with data that may be old.

## Decision

**Quotes choose availability.** They read the running campaigns from Redis.

- For 5 seconds, everyone uses the same copy. Then one request loads it again while the others keep using the old one.
- If PostgreSQL is down, the old copy answers for up to an hour, with `estimate: true`. Coupons are not accepted then.
- If Redis is down, quotes go to PostgreSQL.
- Each process also keeps the campaigns ready to use for one second.

**Reservations choose consistency.** They always read PostgreSQL, and answer 503 when it is down.

The same choice exists without a failure, as PACELC describes: a quote trades a few seconds of freshness for speed, and a
reservation does not.

## Consequences

- A published change can take about 6 seconds to reach the quotes of every process.
- A quote can differ from the reservation that follows. The store sends the total that the customer saw, and the
  reservation refuses a different one.
- A store's key is cached for a minute, so removing a store is not immediate.
- Without Redis, nobody counts wrong coupons, and each process loads the campaigns once per second.
