# 7. What is left to do is in the database

**Status:** accepted

## Context

The open source Sidekiq removes a job from Redis before running it, so a process that is killed loses it. A lost
expiration would hold a unit forever.

## Decision

The database says what is left to do, and a lost job only delays it.

- **Reservations** have no job. A maintenance process looks for the expired ones every second, through a partial index
  that holds only the reserved ones. It skips those that someone else locked, so several processes can work together.
- **Coupon batches** use Sidekiq, because creating a million takes a while. Each slice of 5,000 is copied together with
  the new position. The maintenance process queues again a batch that has not moved for a minute.

The queue has a Redis of its own, which refuses new jobs when it is full. The one for the cache throws old data away.

## Consequences

- A unit can come back a second or so after its 10 minutes.
- There is one more process to run. Two of them can run at once.
- A batch continues up to about a minute after its job was lost.
