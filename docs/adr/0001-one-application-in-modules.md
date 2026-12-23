# 1. One application, in modules

**Status:** accepted

## Context

Reserving a promotion changes its limits, a coupon and an event together. Either all of them change or none does.

## Decision

One Rails application and one PostgreSQL database, divided in modules: campaigns, pricing, redemptions and reporting.
Processes that do different work, such as the API and the background jobs, run the same code separately.

Each module is a folder in `packs`. [Packwerk](https://github.com/Shopify/packwerk) fails CI when one uses another that it
does not declare.

ActiveRecord stays as the way to reach the database. Only the discount calculation is kept free of Rails, because it has
the most rules and gains the most from tests that need nothing else.

## Consequences

- A reservation is one local transaction. Separate services would need a distributed one.
- The modules share a database, and Packwerk only sees Ruby constants. A query that joins tables of two modules gets past
  it.
- Every part has to be deployed together.
