# 8. Events go through an outbox

**Status:** accepted

## Context

Reports and other systems need to know what happened. A program cannot write to PostgreSQL and Kafka in one transaction,
so sending an event right after the commit loses it if the process stops in between.

## Decision

The event is written to a table in the same transaction as the change. A publisher sends what is in the table to Kafka,
and marks it as sent after every replica in sync confirms it.

An event can then arrive twice, but never be lost. The consumer saves the ids of the events with the totals, in one
transaction, and ignores an id that it already has. It tells Kafka that it read the batch only after that.

- Events of one redemption have the same key, so they keep their order. The report does not need it, because adding gives
  the same result in any order.
- An event that cannot be read goes to the topic `promotion-events-dead`, so it does not stop the ones behind it.
- Each event has the version of its format. A new field keeps the version, and a change that breaks readers raises it.

Karafka is used without its paid features.

## Consequences

- When Kafka is down, purchases go on and events wait in the table. Reports are late, and limits are not affected.
- With several publishers, the events of one redemption can be sent out of order.
- Each change writes one more row. Sent events are deleted after 7 days, and the ids of counted ones after 30.
