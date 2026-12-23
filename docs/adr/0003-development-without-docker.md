# 3. Development without Docker

**Status:** accepted

## Context

Part of the work happens on a shared server, as a user without Docker or administrator access. Giving that user Docker
would give it control of the whole server.

## Decision

`bin/setup` downloads one checked binary, [micromamba](https://github.com/mamba-org/micromamba-releases), and uses it to
install Ruby and PostgreSQL from conda-forge in a folder of the user. PostgreSQL opens no network port. It listens on a
socket in a folder that only that user can enter.

CI runs `bin/setup` on a clean machine whenever something that it covers changes.

## Consequences

- It works on Linux x86_64 only. Other systems need their own Ruby and PostgreSQL.
- The main CI job uses the official PostgreSQL image, so both ways of running are tested.
- PostgreSQL is fixed to version 18 and not to an exact release, so two machines can differ in the last number.
