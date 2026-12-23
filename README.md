# supporting-indexes

Tests that show how databases behave, run against the real thing in Docker.

- [bigint-keys](bigint-keys): changing an auto-incremented `int` primary key to `bigint`, in Postgres and MySQL
- [table-rewrites](table-rewrites): catching an `ALTER TABLE` that rewrites the table, in Postgres and MySQL

You need Docker and bash (on Windows, use WSL). Each directory runs on its own:

```sh
./bigint-keys/run                  # every version in versions.txt
./bigint-keys/run mysql:8.4.13     # just one
```

Each version gets its own container, which is deleted at the end. Nothing touches a database outside of it. If Docker Hub rate-limits you, put `REGISTRY=mirror.gcr.io/library/` in front.
