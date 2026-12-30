// What the tests use to set up the database, make two people collide, and compare results.
using System.Data;
using System.Data.Common;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Diagnostics;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Npgsql;
using Npgsql.EntityFrameworkCore.PostgreSQL.Infrastructure;

record Result(int Bookings, int Seats, int Aborted);

static class Harness
{
    public static bool Failed { get; private set; }

    public static void Title(string title) => Console.WriteLine($"  {title}");

    public static void Check<T>(string what, T expected, T actual)
    {
        var ok = Equals(expected, actual);
        Failed |= !ok;
        Console.WriteLine(ok ? $"    ok    {what}" : $"    FAIL  {what}\n          expected {expected}\n          but got  {actual}");
    }

    // A new database with a thousand workshops. Only the first one can have bookings already.
    public static async Task Start(int seats, int booked = 0)
    {
        await using var db = Factory().CreateDbContext();
        await db.Database.EnsureDeletedAsync();
        await db.Database.EnsureCreatedAsync();
        await Sql($"""
            INSERT INTO "Workshops" ("Id", "Seats") SELECT n, {seats} FROM generate_series(1, 1000) n;
            INSERT INTO "Bookings" ("WorkshopId", "Attendee") SELECT 1, 'somebody' FROM generate_series(1, {booked});
            """);
    }

    public static async Task Sql(string sql)
    {
        await using var db = Factory().CreateDbContext();
        await db.Database.ExecuteSqlRawAsync(sql);
    }

    public static PooledDbContextFactory<AppDb> Factory(
        Action<NpgsqlDbContextOptionsBuilder>? npgsql = null, string defaultLevel = "read committed",
        Func<Task>? beforeSaving = null, Action? afterCommit = null) =>
        new(new DbContextOptionsBuilder<AppDb>()
            .UseNpgsql($"Host=127.0.0.1;Username=postgres;Database=tests;Options=-c default_transaction_isolation={defaultLevel.Replace(" ", "\\ ")}", npgsql)
            .AddInterceptors(new BeforeSaving(beforeSaving ?? (() => Task.CompletedTask)), new AfterCommit(afterCommit ?? (() => { })))
            .Options);

    // Two people do something at the same time, and neither saves until both have read.
    public static Task<Result> Race(Func<AppDb, Task> ada, Func<AppDb, Task> grace) => Race("read committed", ada, grace);

    public static async Task<Result> Race(string defaultLevel, Func<AppDb, Task> ada, Func<AppDb, Task> grace)
    {
        var (arrived, both) = (0, new TaskCompletionSource());
        var factory = Factory(defaultLevel: defaultLevel, beforeSaving: () =>
        {
            if (Interlocked.Increment(ref arrived) == 2) both.SetResult();
            return both.Task;
        });
        var aborted = await Task.WhenAll(Aborted(ada), Aborted(grace));

        await using var db = Factory().CreateDbContext();
        return new(await db.Bookings.CountAsync(b => b.WorkshopId == 1),
            (await db.Workshops.SingleAsync(w => w.Id == 1)).Seats, aborted.Sum());

        async Task<int> Aborted(Func<AppDb, Task> work)
        {
            await using var db = factory.CreateDbContext();
            try { await work(db); return 0; }
            catch (Exception e) when (Postgres(e)?.SqlState == PostgresErrorCodes.SerializationFailure) { return 1; }
        }
    }

    // The first commit goes through, but the application gets the error that Npgsql raises when it loses the
    // connection. This only simulates it: the connection is fine.
    public static PooledDbContextFactory<AppDb> LosesTheFirstCommitReply()
    {
        var lost = false;
        return Factory(o => o.EnableRetryOnFailure(), afterCommit: () =>
        {
            if (lost) return;
            lost = true;
            throw new NpgsqlException("Exception while reading from stream", new IOException());
        });
    }

    // Runs work at serializable until it goes through, and meanwhile just before it saves for the first time.
    public static async Task RetryWith(bool newContext, Func<AppDb, Task> work, Func<AppDb, Task> meanwhile)
    {
        var collided = false;
        var factory = Factory(o => o.EnableRetryOnFailure(), beforeSaving: async () =>
        {
            if (collided) return;
            collided = true;
            await using var other = Factory().CreateDbContext();
            await other.In(IsolationLevel.Serializable, () => meanwhile(other));
        });
        if (newContext)
        {
            await factory.InTransaction(async db => { await work(db); return true; });
            return;
        }
        await using var db = factory.CreateDbContext();
        await db.Database.CreateExecutionStrategy().ExecuteAsync(() => db.In(IsolationLevel.Serializable, () => work(db)));
    }

    public static async Task In(this AppDb db, IsolationLevel level, Func<Task> work)
    {
        await using var tx = await db.Database.BeginTransactionAsync(level);
        await work();
        await tx.CommitAsync();
    }

    public static async Task<int> SeatsOf(string attendee)
    {
        await using var db = Factory().CreateDbContext();
        return await db.Bookings.CountAsync(b => b.Attendee == attendee);
    }

    public static async Task<string> ErrorOf(Func<Task> work)
    {
        try { await work(); return "no error"; }
        catch (Exception e) { return Postgres(e)?.MessageText ?? e.GetType().Name; }
    }

    static PostgresException? Postgres(Exception? e) => e as PostgresException ?? (e is null ? null : Postgres(e.InnerException));

    class BeforeSaving(Func<Task> action) : SaveChangesInterceptor
    {
        public override async ValueTask<InterceptionResult<int>> SavingChangesAsync(
            DbContextEventData e, InterceptionResult<int> result, CancellationToken cancel = default)
        {
            await action();
            return result;
        }
    }

    class AfterCommit(Action action) : DbTransactionInterceptor
    {
        public override Task TransactionCommittedAsync(
            DbTransaction tx, TransactionEndEventData e, CancellationToken cancel = default)
        {
            action();
            return Task.CompletedTask;
        }
    }
}
