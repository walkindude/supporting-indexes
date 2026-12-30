# serializable-transactions

What can go wrong when two people book the last seat at the same time, with EF Core and Postgres, and what `SERIALIZABLE` does about it.

```sh
./run                  # every version in versions.txt
./run postgres:18.7    # just one
```

- [Booking.cs](Booking.cs): the code under test, including the wrapper that retries a whole transaction.
- [Tests.cs](Tests.cs): the tests. "Overbooked" is what's expected there: it shows that a level isn't enough.
- [require-serializable.sql](require-serializable.sql): a trigger that refuses any other level.
- [Harness.cs](Harness.cs): the plumbing that makes two transactions collide every time. You can skip it.

The .NET SDK runs in Docker too, so you don't need to install it. The exit code is 0 if everything passes, 1 if a test failed, and 2 if something didn't build or start.
