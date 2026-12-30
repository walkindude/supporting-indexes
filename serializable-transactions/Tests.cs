using Microsoft.EntityFrameworkCore;
using static App;
using static Harness;
using static System.Data.IsolationLevel;

Title("Two people go for the last seat");

await Start(seats: 1);
Check("reads outside of the transaction, SaveChanges at read committed: overbooked",
    new(Bookings: 2, Seats: 1, Aborted: 0),
    await Race(
        db => Book(db, 1, "Ada"),
        db => Book(db, 1, "Grace")));

// Saving a single row gets the default level (see the last tests).
await Start(seats: 1);
Check("reads outside of the transaction, SaveChanges at serializable: overbooked",
    new(Bookings: 2, Seats: 1, Aborted: 0),
    await Race("serializable",
        db => Book(db, 1, "Ada"),
        db => Book(db, 1, "Grace")));

await Start(seats: 1);
Check("everything at read committed: overbooked",
    new(Bookings: 2, Seats: 1, Aborted: 0),
    await Race(
        db => db.In(ReadCommitted, () => Book(db, 1, "Ada")),
        db => db.In(ReadCommitted, () => Book(db, 1, "Grace"))));

await Start(seats: 1);
Check("everything at repeatable read: overbooked",
    new(Bookings: 2, Seats: 1, Aborted: 0),
    await Race(
        db => db.In(RepeatableRead, () => Book(db, 1, "Ada")),
        db => db.In(RepeatableRead, () => Book(db, 1, "Grace"))));

await Start(seats: 1);
Check("everything at serializable: one of them is aborted",
    new(Bookings: 1, Seats: 1, Aborted: 1),
    await Race(
        db => db.In(Serializable, () => Book(db, 1, "Ada")),
        db => db.In(Serializable, () => Book(db, 1, "Grace"))));

await Start(seats: 1);
Check("one at serializable, one at read committed: overbooked",
    new(Bookings: 2, Seats: 1, Aborted: 0),
    await Race(
        db => db.In(Serializable, () => Book(db, 1, "Ada")),
        db => db.In(ReadCommitted, () => Book(db, 1, "Grace"))));

await Start(seats: 1);
Check("one at serializable, one locking the workshop at read committed: overbooked",
    new(Bookings: 2, Seats: 1, Aborted: 0),
    await Race(
        db => db.In(Serializable, () => Book(db, 1, "Ada")),
        db => db.In(ReadCommitted, async () =>
        {
            await db.Database.ExecuteSqlAsync($"""SELECT FROM "Workshops" WHERE "Id" = 1 FOR UPDATE""");
            await Book(db, 1, "Grace");
        })));

Title("Somebody books the second seat while an admin lowers the seats to one");

await Start(seats: 2, booked: 1);
Check("only the booking is serializable: overbooked",
    new(Bookings: 2, Seats: 1, Aborted: 0),
    await Race(
        db => db.In(Serializable, () => Book(db, 1, "Ada")),
        db => ChangeSeats(db, 1, seats: 1)));

await Start(seats: 2, booked: 1);
var admin = await Race(
    db => db.In(Serializable, () => Book(db, 1, "Ada")),
    db => db.In(Serializable, () => ChangeSeats(db, 1, seats: 1)));
Check("both are serializable: one of them is aborted", 1, admin.Aborted);
Check("both are serializable: not overbooked", true, admin.Bookings <= admin.Seats);

Title("Retrying");

await Start(seats: 1);
var factory = Factory(o => o.EnableRetryOnFailure());
var booked = await Task.WhenAll(
    factory.InTransaction(db => Book(db, 1, "Ada")),
    factory.InTransaction(db => Book(db, 1, "Grace")));
Check("whoever comes second is told that it's full", 1, booked.Count(b => b));

// Grace books after Ada has read, so Ada's first attempt fails in SaveChanges.
await Start(seats: 10);
await RetryWith(newContext: true, db => Book(db, 1, "Ada"), meanwhile: db => Book(db, 1, "Grace"));
Check("a new DbContext for every attempt: Ada gets one seat", 1, await SeatsOf("Ada"));

await Start(seats: 10);
await RetryWith(newContext: false, db => Book(db, 1, "Ada"), meanwhile: db => Book(db, 1, "Grace"));
Check("the same DbContext for every attempt: Ada gets two seats", 2, await SeatsOf("Ada"));

await Start(seats: 1);
Check("a transaction of your own, without an execution strategy: EF Core refuses",
    nameof(InvalidOperationException),
    await ErrorOf(async () =>
    {
        await using var db = factory.CreateDbContext();
        await db.In(Serializable, () => Book(db, 1, "Ada"));
    }));

Title("The commit goes through, but the reply never arrives (simulated), so EF Core tries again");

await Start(seats: 1);
Check("Ada booked the last seat: she's told that it's full",
    false, await LosesTheFirstCommitReply().InTransaction(db => Book(db, 1, "Ada")));
Check("...but the seat is hers", 1, await SeatsOf("Ada"));

await Start(seats: 10);
await LosesTheFirstCommitReply().InTransaction(db => Book(db, 1, "Ada"));
Check("there are seats left: she gets two", 2, await SeatsOf("Ada"));

await Start(seats: 10);
await Sql("""CREATE UNIQUE INDEX one_each ON "Bookings" ("WorkshopId", "Attendee")""");
Check("there are seats left, and a unique index: she gets an error",
    "duplicate key value violates unique constraint \"one_each\"",
    await ErrorOf(() => LosesTheFirstCommitReply().InTransaction(db => Book(db, 1, "Ada"))));
Check("...but one seat is hers", 1, await SeatsOf("Ada"));

await Start(seats: 1);
var requestId = Guid.NewGuid();
Check("the outcome is saved under a request ID: she's told that she booked it",
    true, await LosesTheFirstCommitReply().InTransaction(db => Once(db, requestId, () => Book(db, 1, "Ada"))));
Check("...and only once", 1, await SeatsOf("Ada"));

Title("Refusing transactions that aren't serializable, with require-serializable.sql");

foreach (var level in new[] { ReadCommitted, RepeatableRead, Serializable })
{
    await Start(seats: 1);
    await Sql(File.ReadAllText("require-serializable.sql"));
    await using var db = Factory().CreateDbContext();
    Check($"{level} is {(level == Serializable ? "allowed" : "refused")}",
        level == Serializable ? "no error" : "INSERT on Bookings must be serializable",
        await ErrorOf(() => db.In(level, () => Book(db, 1, "Ada"))));
}

Title("With default_transaction_isolation = serializable, EF Core doesn't always use it");

await Start(seats: 1);
await Sql(File.ReadAllText("require-serializable.sql"));
var defaults = Factory(defaultLevel: "serializable");

Check("SaveChanges with one row does", "no error", await ErrorOf(async () =>
{
    await using var db = defaults.CreateDbContext();
    db.Add(new Booking { WorkshopId = 1, Attendee = "Ada" });
    await db.SaveChangesAsync();
}));

Check("SaveChanges with two rows doesn't", "INSERT on Bookings must be serializable", await ErrorOf(async () =>
{
    await using var db = defaults.CreateDbContext();
    db.Add(new Booking { WorkshopId = 1, Attendee = "Ada" });
    db.Add(new Booking { WorkshopId = 1, Attendee = "Grace" });
    await db.SaveChangesAsync();
}));

Check("BeginTransaction() doesn't", "INSERT on Bookings must be serializable", await ErrorOf(async () =>
{
    await using var db = defaults.CreateDbContext();
    await using var tx = await db.Database.BeginTransactionAsync();
    db.Add(new Booking { WorkshopId = 1, Attendee = "Ada" });
    await db.SaveChangesAsync();
}));

Title("Two people book different workshops, both at serializable, with 100,000 bookings in the table");

foreach (var (what, index, bookingsEach, grace, aborted) in new[]
{
    ("no index: one is aborted", false, 20, 900, 1),
    ("an index: both go through", true, 20, 900, 0),
    ("an index, but the workshops are next to each other in it: one is aborted", true, 20, 2, 1),
    // By default, a transaction that reads more than 32 pages of a table counts as having read all of it.
    ("an index, but too many bookings to count: one is aborted", true, 100, 900, 1),
})
{
    await Start(seats: 1000);
    await Sql($"""
        INSERT INTO "Bookings" ("WorkshopId", "Attendee")
        SELECT n % (100000 / {bookingsEach}) + 1, 'somebody' FROM generate_series(1, 100000) n;
        ANALYZE;
        """);
    if (!index) await Sql("""DROP INDEX "IX_Bookings_WorkshopId";""");
    var race = await Race(
        db => db.In(Serializable, () => Book(db, 1, "Ada")),
        db => db.In(Serializable, () => Book(db, grace, "Grace")));
    Check(what, aborted, race.Aborted);
}

return Failed ? 1 : 0;
