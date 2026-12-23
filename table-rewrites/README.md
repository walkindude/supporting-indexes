# table-rewrites

Which `ALTER TABLE` statements rewrite the table, and how to make them fail on an empty one.

```sh
./run                  # every version in versions.txt
./run mysql:8.4.13     # just one
```

Each script runs statement by statement, and everything the database says is compared with the recorded output. The errors in there are expected.

| | Script | Output |
|---|---|---|
| Postgres: an event trigger that vetoes rewrites | [postgres.sql](postgres.sql) | [postgres.out](postgres.out) |
| MySQL: `ALGORITHM` and `LOCK` | [mysql.sql](mysql.sql) | [mysql.out](mysql.out) |

The exit code is 0 if the output matches, 1 if it doesn't, and 2 if a database didn't start or stopped halfway.
