# 10. A separate process checks the numbers

**Status:** accepted

## Context

The code that counts units can have a mistake, and customers would notice it before anyone here. A process can also stop
without any request failing: reservations would no longer expire, or events would no longer leave.

## Options

- **Measure inside each process.** Simple, but a process that stopped says nothing, and a wrong counter reports itself as
  right.
- **Ask PostgreSQL from another process.** The tables say how late the work is, whoever does it.

## Decision

`processes:monitor` reads the database every 15 seconds with a user that can only read. It adds up every reservation
again and compares the sums with the limits, and it measures how old the oldest late reservation and event are. The API
only counts its own requests. Prometheus collects both, on a port that is not published, and Grafana has seven alarms.

## Consequences

- A stopped process rings an alarm even though it cannot report anything, and one alarm watches the monitor itself.
- Each comparison is one statement, so it sees one moment and never a reservation in progress.
- The comparison reads every reservation. With millions of them it should run on a replica, or only over recent
  campaigns.
- Kafka is not measured directly. An event that was sent and is missing in the reports shows the same problem.
