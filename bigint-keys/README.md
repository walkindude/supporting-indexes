# bigint-keys

What happens when you change an auto-incremented `int` primary key to `bigint`, and what can still run out of ids afterwards. Each scenario sets up the broken case, checks how it breaks, then applies the fix and checks that too.

```sh
./run                  # every version in versions.txt
./run mysql:8.4.13     # just one
```

The exit code is 0 only if everything passed.

| | Postgres | MySQL |
|---|---|---|
| The counter | `serial` keeps an integer sequence, identity columns don't | `MODIFY` drops `AUTO_INCREMENT`, in strict mode and not |
| Adding a new column and swapping it in | handing the sequence over, or failing to | |
| `order_items.order_id` still an `int` | with and without a foreign key | with a foreign key, and without one in strict mode and not |
| Transactions | `setval` isn't rolled back | `ALTER TABLE` commits |

The scenarios are in [postgres/scenarios.sh](postgres/scenarios.sh) and [mysql/scenarios.sh](mysql/scenarios.sh).

## Checking your own schema

[postgres/check.sql](postgres/check.sql) and [mysql/check.sql](mysql/check.sql) move the counter past the `int` limit and insert a row on each side. Change the table names to yours, and run them after your migrations on a database you can throw away, because they can't be rolled back:

```sh
psql -XqAt -f postgres/check.sql | grep -x '2147483648|2147483648'
mysql -N shop < mysql/check.sql | grep -x $'2147483648\t2147483648'
```

`grep` fails if that row isn't there, so your build does too. Looking at the stored values matters, because in some of the broken cases both inserts succeed.

[postgres/find-leftovers.sql](postgres/find-leftovers.sql) lists the `bigint` columns that are still fed by a smaller sequence. It only reads the catalogue.
