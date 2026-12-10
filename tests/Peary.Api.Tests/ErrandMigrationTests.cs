using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
using Peary.Api.Tests.Infrastructure;
using Peary.Domain.Errands;
using Peary.Infrastructure.Persistence;

namespace Peary.Api.Tests;

/// <summary>
/// The migration that turns tasks and appointments into errands (ADR 0010), on rows in the old shape in a database of
/// its own.
/// </summary>
[Collection(ApiCollection.Name)]
public sealed class ErrandMigrationTests(PearyApiFactory factory) : IAsyncLifetime
{
    private const string Before = "KeepDeletedAccountsForTokenLifetime";

    private static readonly Guid Ana = Guid.NewGuid(), Luis = Guid.NewGuid();
    private static readonly Guid Madrid = Guid.NewGuid(), Mars = Guid.NewGuid();

    private PearyDbContext _db = null!;

    public async Task InitializeAsync()
    {
        var connection = await factory.WithDbAsync(db => Task.FromResult(db.Database.GetConnectionString()!));
        connection = new SqlConnectionStringBuilder(connection) { InitialCatalog = $"migration-{Guid.NewGuid():N}" }
            .ConnectionString;
        _db = new PearyDbContext(new DbContextOptionsBuilder<PearyDbContext>().UseSqlServer(connection).Options);
        await _db.GetService<IMigrator>().MigrateAsync(Before);
        await _db.Database.ExecuteSqlAsync($"""
            INSERT Users (Id, Name, Email, CreatedAt) VALUES
                ({Ana}, 'Ana', 'ana@example.com', SYSUTCDATETIME()),
                ({Luis}, 'Luis', 'luis@example.com', SYSUTCDATETIME());
            INSERT Groups (Id, Name, TimeZone, CreatedAt) VALUES
                ({Madrid}, 'Casa', 'Europe/Madrid', SYSUTCDATETIME()),
                ({Mars}, 'Marte', 'Mars/Olympus_Mons', SYSUTCDATETIME());
            """);
    }

    public async Task DisposeAsync()
    {
        await _db.Database.EnsureDeletedAsync();
        await _db.DisposeAsync();
    }

    [Fact]
    public async Task AnErrand_BecomesAnErrandOfOtherCategory_WithItsFieldsKept()
    {
        var (id, next) = (Guid.NewGuid(), Guid.NewGuid());
        await InsertTaskAsync(next, Madrid, "2090-06-02", "17:30", null, "Open");
        await _db.Database.ExecuteSqlAsync($"""
            INSERT Tasks (Id, GroupId, Title, Notes, AssigneeId, DueDate, DueTime, Recurrence, DayOfMonth,
                ReminderMinutesBefore, ReminderAt, Status, CompletedAt, CompletedById, NextTaskId, CreatedById, CreatedAt,
                UpdatedAt, Version)
            VALUES ({id}, {Madrid}, 'Dentista', 'Tarjeta', {Luis}, '2090-05-31', '17:30', 'Daily', 31,
                60, '2090-05-31T14:30:00', 'Done', '2090-05-31T10:00:00', {Ana}, {next}, {Ana}, '2026-11-01T10:00:00',
                '2026-11-02T10:00:00', NEWID());
            """);

        await MigrateAsync();

        var errand = await ErrandAsync(id);
        Assert.Equal(
            ("Dentista", ErrandCategory.Other, "Tarjeta", (Guid?)Luis, new DateOnly(2090, 5, 31), (TimeOnly?)new TimeOnly(17, 30)),
            (errand.Title, errand.Category, errand.Notes, errand.AssigneeId, errand.Date, errand.StartTime));
        Assert.Equal(
            ((TimeOnly?)null, (string?)null, ErrandRecurrence.Daily, 31, ErrandReminder.Hour1),
            (errand.EndTime, errand.Location, errand.Recurrence, errand.DayOfMonth, errand.Reminder));
        Assert.Equal(
            (ErrandStatus.Done, (Guid?)Ana, (Guid?)next, (Guid?)Ana),
            (errand.Status, errand.CompletedById, errand.NextErrandId, errand.CreatedById));
        Assert.Equal(new DateTime(2026, 11, 2, 10, 0, 0), errand.UpdatedAt);
        // The repair computes it again (ADR 0005)
        Assert.Null(errand.ReminderAt);
    }

    [Theory]
    [InlineData(0, "AtStart")]
    [InlineData(15, "Minutes30")]
    [InlineData(30, "Minutes30")]
    [InlineData(45, "Hour1")]
    [InlineData(60, "Hour1")]
    [InlineData(90, "Hours2")]
    [InlineData(120, "Hours2")]
    [InlineData(121, "DayBefore")]
    [InlineData(1440, "DayBefore")]
    [InlineData(10080, "DayBefore")]
    public async Task AnErrandsReminder_BecomesTheClosestThatIsNotLater_OrADayBeforeIfItWasEarlier(int minutesBefore, string reminder)
    {
        var id = Guid.NewGuid();
        await InsertTaskAsync(id, Madrid, "2090-06-01", "17:30", minutesBefore, "Open");

        await MigrateAsync();

        Assert.Equal(Enum.Parse<ErrandReminder>(reminder), (await ErrandAsync(id)).Reminder);
    }

    [Fact]
    public async Task AnErrandWithoutATime_HasNoReminder()
    {
        var (none, whole) = (Guid.NewGuid(), Guid.NewGuid());
        await InsertTaskAsync(none, Madrid, "2090-06-01", "17:30", null, "Open");
        await InsertTaskAsync(whole, Madrid, "2090-06-01", null, null, "Open");

        await MigrateAsync();

        Assert.Equal(ErrandReminder.None, (await ErrandAsync(none)).Reminder);
        var errand = await ErrandAsync(whole);
        Assert.Equal(((TimeOnly?)null, ErrandReminder.None), (errand.StartTime, errand.Reminder));
    }

    // 23:30 UTC on 28 March 2026 is already the 29th in Madrid (+1): its creation day, in the group's zone
    [Fact]
    public async Task AnErrandWithoutADate_FallsOnTheDayItWasCreated_InTheGroupsZone_OrUtcIfItIsUnknown()
    {
        var (inMadrid, onMars) = (Guid.NewGuid(), Guid.NewGuid());
        await InsertTaskAsync(inMadrid, Madrid, null, null, null, "Open", createdAt: "2026-03-28T23:30:00");
        await InsertTaskAsync(onMars, Mars, null, null, null, "Open", createdAt: "2026-03-28T23:30:00");

        await MigrateAsync();

        var errand = await ErrandAsync(inMadrid);
        Assert.Equal((new DateOnly(2026, 3, 29), 29), (errand.Date, errand.DayOfMonth));
        Assert.Equal(new DateOnly(2026, 3, 28), (await ErrandAsync(onMars)).Date);
    }

    [Fact]
    public async Task AnAppointment_BecomesAnEventOnItsFirstDay_ForItsOnlyParticipant_OrForEveryone()
    {
        var (one, two, none) = (Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid());
        await InsertEventAsync(one, "2090-07-01", "10:00", "2090-07-01", "11:30", 30, Luis);
        await InsertEventAsync(two, "2090-07-01", "18:00", "2090-07-01", "19:00", null, Ana, Luis);
        await InsertEventAsync(none, "2090-07-01", null, "2090-07-01", null, null);

        await MigrateAsync();

        var errand = await ErrandAsync(one);
        Assert.Equal(
            ("Tutoría", ErrandCategory.Event, "Libreta", "Colegio", (Guid?)Luis),
            (errand.Title, errand.Category, errand.Notes, errand.Location, errand.AssigneeId));
        Assert.Equal(
            (new DateOnly(2090, 7, 1), (TimeOnly?)new TimeOnly(10, 0), (TimeOnly?)new TimeOnly(11, 30)),
            (errand.Date, errand.StartTime, errand.EndTime));
        Assert.Equal(
            (ErrandRecurrence.None, ErrandReminder.Minutes30, ErrandStatus.Open, (Guid?)Ana, 1),
            (errand.Recurrence, errand.Reminder, errand.Status, errand.CreatedById, errand.DayOfMonth));
        Assert.Null((await ErrandAsync(two)).AssigneeId);
        Assert.Equal(((Guid?)null, (TimeOnly?)null), ((await ErrandAsync(none)).AssigneeId, (await ErrandAsync(none)).StartTime));
    }

    [Fact]
    public async Task AnAppointmentThatAlreadyEnded_IsDoneByNobody_AndOneStillGoingOnStaysOpen()
    {
        var (past, going) = (Guid.NewGuid(), Guid.NewGuid());
        await InsertEventAsync(past, "2020-03-02", "10:00", "2020-03-02", "11:00", 30, Luis);
        await InsertEventAsync(going, "2020-03-02", null, "2090-03-02", null, null);
        var before = DateTime.UtcNow.AddSeconds(-5);

        await MigrateAsync();

        var done = await ErrandAsync(past);
        Assert.Equal((ErrandStatus.Done, (Guid?)null), (done.Status, done.CompletedById));
        Assert.InRange(done.CompletedAt!.Value, before, DateTime.UtcNow.AddSeconds(5));
        Assert.Equal((ErrandStatus.Open, (DateTime?)null), ((await ErrandAsync(going)).Status, (await ErrandAsync(going)).CompletedAt));
    }

    [Theory]
    [InlineData("2090-07-01", "10:00", "2090-07-03", "12:00")]
    [InlineData("2090-07-01", "23:00", "2090-07-02", "01:00")]
    [InlineData("2090-07-01", "18:00", "2090-07-01", "17:00")]
    [InlineData("2090-07-01", "18:00", "2090-07-01", "18:00")]
    [InlineData("2090-07-01", null, "2090-07-01", "18:00")]
    public async Task AnAppointmentsEnd_IsKeptOnlyIfItIsLaterTheSameDay(
        string startDate, string? startTime, string endDate, string endTime)
    {
        var id = Guid.NewGuid();
        await InsertEventAsync(id, startDate, startTime, endDate, endTime, null);

        await MigrateAsync();

        var errand = await ErrandAsync(id);
        Assert.Equal(DateOnly.Parse(startDate), errand.Date);
        Assert.Null(errand.EndTime);
    }

    [Fact]
    public async Task TheAttachments_GoWithTheirErrand_AndTheOldTablesAreGone()
    {
        var (task, file) = (Guid.NewGuid(), Guid.NewGuid());
        await InsertTaskAsync(task, Madrid, "2090-06-01", null, null, "Open");
        await _db.Database.ExecuteSqlAsync($"""
            INSERT TaskAttachments (Id, GroupId, TaskId, FileName, ContentType, SizeBytes, UploadedById, UploadedAt)
            VALUES ({file}, {Madrid}, {task}, 'receta.pdf', 'application/pdf', 1234, {Luis}, '2026-11-01T10:00:00');
            """);

        await MigrateAsync();

        var attachment = await _db.ErrandAttachments.AsNoTracking().SingleAsync();
        Assert.Equal(
            (file, Madrid, task, "receta.pdf", "application/pdf", 1234L, (Guid?)Luis),
            (attachment.Id, attachment.GroupId, attachment.ErrandId, attachment.FileName, attachment.ContentType,
                attachment.SizeBytes, attachment.UploadedById));
        var tables = await _db.Database
            .SqlQuery<string>($"SELECT name AS Value FROM sys.tables WHERE name IN ('Tasks', 'Events', 'EventParticipants', 'TaskAttachments')")
            .ToListAsync();
        Assert.Empty(tables);
    }

    [Fact]
    public async Task AConvertedErrand_CanBeChanged_AndGetsItsReminderInstant()
    {
        var id = Guid.NewGuid();
        await InsertTaskAsync(id, Madrid, "2090-06-01", "17:30", 60, "Open");
        await MigrateAsync();

        var errand = await _db.Errands.SingleAsync(e => e.Id == id);
        errand.Change(errand.Details with { Title = "Otra" }, DateTime.UtcNow, "Europe/Madrid");
        await _db.SaveChangesAsync();

        Assert.Equal(
            new DateTime(2090, 6, 1, 14, 30, 0, DateTimeKind.Utc),
            (await _db.Errands.AsNoTracking().SingleAsync(e => e.Id == id)).ReminderAt);
    }

    private Task MigrateAsync() => _db.GetService<IMigrator>().MigrateAsync();

    private Task<Errand> ErrandAsync(Guid id) => _db.Errands.AsNoTracking().SingleAsync(e => e.Id == id);

    private Task InsertTaskAsync(
        Guid id, Guid groupId, string? dueDate, string? dueTime, int? minutesBefore, string status,
        string createdAt = "2026-11-01T10:00:00") =>
        _db.Database.ExecuteSqlAsync($"""
            INSERT Tasks (Id, GroupId, Title, DueDate, DueTime, Recurrence, ReminderMinutesBefore, Status, CreatedById,
                CreatedAt, UpdatedAt, Version)
            VALUES ({id}, {groupId}, 'Recado', {dueDate}, {dueTime}, 'None', {minutesBefore}, {status}, {Ana},
                {createdAt}, {createdAt}, NEWID());
            """);

    private async Task InsertEventAsync(
        Guid id, string startDate, string? startTime, string endDate, string? endTime, int? minutesBefore,
        params Guid[] participants)
    {
        await _db.Database.ExecuteSqlAsync($"""
            INSERT Events (Id, GroupId, Title, Notes, StartDate, StartTime, EndDate, EndTime, Location,
                ReminderMinutesBefore, CreatedById, CreatedAt, UpdatedAt, Version)
            VALUES ({id}, {Madrid}, 'Tutoría', 'Libreta', {startDate}, {startTime}, {endDate}, {endTime}, 'Colegio',
                {minutesBefore}, {Ana}, '2026-11-01T10:00:00', '2026-11-01T10:00:00', NEWID());
            """);
        foreach (var participant in participants)
        {
            await _db.Database.ExecuteSqlAsync(
                $"INSERT EventParticipants (EventId, UserId, GroupId) VALUES ({id}, {participant}, {Madrid})");
        }
    }
}
