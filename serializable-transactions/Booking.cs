// The code under test: taking bookings for workshops with a limited number of seats.
using System.Data;
using Microsoft.EntityFrameworkCore;

class Workshop { public int Id { get; set; } public int Seats { get; set; } }
class Booking { public int Id { get; set; } public int WorkshopId { get; set; } public required string Attendee { get; set; } }

class AppDb(DbContextOptions<AppDb> options) : DbContext(options)
{
    public DbSet<Workshop> Workshops => Set<Workshop>();
    public DbSet<Booking> Bookings => Set<Booking>();

    protected override void OnModelCreating(ModelBuilder model) =>
        model.Entity<Booking>().HasIndex(b => b.WorkshopId);
}

static class App
{
    public static async Task<bool> Book(AppDb db, int workshopId, string attendee)
    {
        var workshop = await db.Workshops.SingleAsync(w => w.Id == workshopId);
        var taken = await db.Bookings.CountAsync(b => b.WorkshopId == workshopId);

        if (taken >= workshop.Seats)
            return false;

        db.Bookings.Add(new Booking { WorkshopId = workshopId, Attendee = attendee });
        await db.SaveChangesAsync();
        return true;
    }

    // The admin page: you can't have fewer seats than bookings.
    public static async Task<bool> ChangeSeats(AppDb db, int workshopId, int seats)
    {
        var workshop = await db.Workshops.SingleAsync(w => w.Id == workshopId);
        var taken = await db.Bookings.CountAsync(b => b.WorkshopId == workshopId);

        if (taken > seats)
            return false;

        workshop.Seats = seats;
        await db.SaveChangesAsync();
        return true;
    }

    // Runs all of it again, with a new DbContext, when Postgres says 40001.
    public static async Task<T> InTransaction<T>(
        this IDbContextFactory<AppDb> factory, Func<AppDb, Task<T>> work)
    {
        await using var outer = await factory.CreateDbContextAsync();
        return await outer.Database.CreateExecutionStrategy().ExecuteAsync(async () =>
        {
            await using var db = await factory.CreateDbContextAsync(); // a new one every time
            await using var tx = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable);
            var result = await work(db);
            await tx.CommitAsync();
            return result;
        });
    }
}
