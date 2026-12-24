# 9. Two ways to count units

**Status:** accepted

## Context

In a flash sale everyone wants the same limit. With a counter, each reservation locks that row until it commits, so the
others wait in a line.

## Options

- **Counter:** one row with two numbers. It works for units, uses and budgets of any size.
- **Rows:** one row for each unit. A reservation takes free rows with `FOR UPDATE SKIP LOCKED`, so nobody waits.

Both pass the same tests, and neither sold a unit too many. This is the slowest answer for 95% of the reservations of one
product, in two runs of 12 seconds:

| Reservations per second | Counter              | Rows           |
| ----------------------: | -------------------- | -------------- |
|                     100 | 21 ms                | 15 ms          |
|                     200 | 139 and 40 ms        | 82 and 42 ms   |
|                     300 | 1.5 and 1.0 s, and some requests were not sent | 309 and 304 ms |

The rate of 100 was measured once.

## Decision

The counter is the default. A campaign can ask for rows for its units, for a sale that expects more than about 200
reservations per second of one product.

## Consequences

- Up to 200 per second there is no clear difference, so the simpler one wins.
- Rows allow up to 100,000 units in a campaign, because each one takes space and has to be created with the campaign.
- With rows, a customer can hear "sold out" while the last unit is held by a transaction that will be undone. Trying again
  works.
- With rows, reading how many are left counts the rows of the campaign.
- After units run out, both answer from the cache for one second. A unit that comes back can take that long to be sold.
