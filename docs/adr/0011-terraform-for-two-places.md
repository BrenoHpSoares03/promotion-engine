# 11. Terraform describes a computer and AWS

**Status:** accepted

## Context

The infrastructure should be code that anyone can review and repeat. This project has no budget for cloud servers.

## Decision

There are two separate descriptions, and both run the same image.

- [`infra/local`](../../infra/local) creates everything on one computer, in Docker. CI applies it, runs a purchase in it,
  checks that nothing changed by itself, and removes it.
- [`infra/aws`](../../infra/aws) is a design for ECS Fargate, RDS, ElastiCache and MSK. CI validates it and
  [plans it against an imitation of AWS](../../infra/aws/tests/design.tftest.hcl), so it needs no account. **It was never
  deployed.** Quotas, costs and real performance were not checked.

What the AWS design decides:

- **PostgreSQL has a synchronous copy** in another zone. A reservation that was confirmed is not lost with a zone.
- **The balancer asks if the API is alive, not if it is ready.** Without PostgreSQL, the API still prices carts as an
  estimate. Taking it out would turn one failure into two.
- **Each process has only its own secrets**, and only the listed connections between parts are allowed.
- **Passwords never reach the state of Terraform**, because they are ephemeral values.
- **The code cannot be changed while it runs.** The file system is read-only, also in `infra/local`.

## Consequences

- Prometheus and Grafana are only in the local environment. The AWS design has alarms from CloudWatch, but not the one
  that compares limits with reservations.
- `docker compose up` and `infra/local` describe the same containers twice. Compose is the quick way to try the project.
- ElastiCache has no Redis 8, so the design uses Valkey 8, which was not tested with this project.
