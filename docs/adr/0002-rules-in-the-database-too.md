# 2. PostgreSQL enforces the rules too

**Status:** accepted

## Context

The application will check every limit before using it. A bug, a script or a manual fix can still write to the tables
directly, and selling more than a promotion allows costs real money.

## Decision

- Amounts are `bigint` minor units, such as cents. Percentages are whole hundredths of a percent. Nothing is floating point.
- Uses, uses per customer, budget and flash sale units are all rows of `limits`, protected by one check constraint.
- A published campaign version and its offers cannot change. The offer trigger locks the version, so an offer cannot slip
  in while the version is being published.
- A redemption can only change its status, and only along the allowed paths. An expired one can still be confirmed,
  because a payment may arrive late. The limits then have to be taken again.
- The application uses the role `promotion_app`, and the tables belong to another one. `db/permissions.sql` lists all that
  the role may do, and is applied after every migration.
- The schema is kept as SQL, because the Ruby format cannot describe triggers.

## Consequences

- The rules exist twice, in Ruby and in SQL, and the tests have to cover both.
- PostgreSQL does not check that `reserved` equals the sum of the active redemptions. That would need a trigger on the
  busiest rows. A separate process will compare them.
- The owner of the tables can still disable a trigger.
