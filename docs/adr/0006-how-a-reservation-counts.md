# 6. How a reservation counts

**Status:** accepted

## Context

In a flash sale, thousands of requests want the same units, and each cart may also use a budget, a limit per customer and
a coupon. Selling one unit too many is worse than refusing one.

## Decision

A reservation is one short transaction at the isolation level Read Committed:

1. Insert the redemption. A unique key makes a repeated request wait and then return the first answer.
2. Claim the single-use coupon. A unique index over the active claims decides between two requests.
3. Count every limit in one statement, `UPDATE ... WHERE reserved + confirmed + amount <= max`. If any limit has no room,
   everything is undone.

The price is calculated before the transaction, and the limits come last, so the row that everyone wants stays locked for
the shortest time. Limits are locked in the order of their ids, so two carts never wait for each other in a circle.

Confirming, releasing and expiring first lock the redemption. Whoever comes second sees what the first one did.

## Alternatives

- **Serializable isolation** would also be correct, but in a flash sale most transactions would fail and have to start
  again.
- **Counting in Redis** is faster, but the counter and the reservation would live in two systems. A crash between them
  leaves a wrong count.
- **Read and then update** lets two requests see the same last unit.

## Consequences

- Requests for the same limit wait in a line. A second strategy, with one row for each unit, will be compared with this
  one under load.
- A campaign that ends between the calculation and the transaction, a few milliseconds, still accepts that reservation.
- A refusal is not stored. The same key can try again, and may succeed if someone gave units back.
