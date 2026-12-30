# missing-indexes

Catching a query that has no index to use, on an empty table. Postgres 16 and later.

```sh
./run                  # every version in versions.txt
./run postgres:18.7    # just one
```

- [check.sql](check.sql) is the check to copy: put your own queries in it, and run it in CI after your migrations.
- [postgres.sql](postgres.sql) shows what it catches, next to a simpler check that only looks for sequential scans. It runs statement by statement, and everything the database says is compared with [postgres.out](postgres.out). The errors in there are expected.

The exit code is 0 if the output matches, 1 if it doesn't, and 2 if a database didn't start or stopped halfway.
