using Peary.Domain.Calendar;
using Peary.Domain.Common;
using Peary.Domain.Events;
using Peary.Domain.Groups;
using Peary.Domain.Shifts;

namespace Peary.UnitTests.Domain;

public class CalendarDatesTests
{
    [Theory]
    [InlineData("2026-12-01", "2026-12-01", true)]
    [InlineData("2026-12-01", "2026-12-31", true)]
    [InlineData("2028-01-01", "2029-01-01", true)] // a leap year: 366 days apart
    [InlineData("2026-01-01", "2027-01-02", true)]
    [InlineData("2026-01-01", "2027-01-03", false)]
    [InlineData("2026-12-02", "2026-12-01", false)]
    public void IsValidRange_AllowsUpTo366DaysApart(string from, string to, bool valid)
    {
        Assert.Equal(valid, CalendarDates.IsValidRange(DateOnly.Parse(from), DateOnly.Parse(to)));
    }

    [Theory]
    [InlineData("1999-12-31", false)]
    [InlineData("2000-01-01", true)]
    [InlineData("2100-12-31", true)]
    [InlineData("2101-01-01", false)]
    public void IsWritable_Between2000And2100(string date, bool writable)
    {
        Assert.Equal(writable, CalendarDates.IsWritable(DateOnly.Parse(date)));
    }
}

public class ShiftTypeTests
{
    private static readonly DateTime Now = new(2026, 11, 29, 10, 0, 0, DateTimeKind.Utc);
    private static readonly Guid Ana = Guid.NewGuid();

    private static ShiftTypeDetails Details(
        string name = "Mañana",
        string code = "M",
        string color = "#f4a261",
        TimeOnly? start = null,
        TimeOnly? end = null) => new(name, code, color, start, end);

    [Fact]
    public void Create_TrimsAndUppercasesTheColor()
    {
        var type = ShiftType.Create(Ana, Details(name: "  Mañana ", code: " M "), existingCount: 0, Now);

        Assert.Equal(("Mañana", "M", "#F4A261"), (type.Name, type.Code, type.Color));
        Assert.Equal(Ana, type.UserId);
    }

    [Fact]
    public void Create_ANightShift_EndsBeforeItStarts()
    {
        var type = ShiftType.Create(Ana, Details("Noche", "N", "#264653", new(23, 0), new(7, 0)), 0, Now);

        Assert.Equal((new TimeOnly(23, 0), new TimeOnly(7, 0)), (type.StartTime!.Value, type.EndTime!.Value));
    }

    public static TheoryData<ShiftTypeDetails> InvalidDetails => new()
    {
        Details(name: ""),
        Details(name: "  "),
        Details(name: new string('a', ShiftType.NameMaxLength + 1)),
        Details(code: ""),
        Details(code: "MAÑA"),
        Details(color: "F4A261"),
        Details(color: "#F4A26"),
        Details(color: "#GGGGGG"),
        Details(color: "red"),
        Details(start: new TimeOnly(7, 0)),
        Details(end: new TimeOnly(15, 0)),
    };

    [Theory]
    [MemberData(nameof(InvalidDetails))]
    public void Create_BreakingARule_Throws(ShiftTypeDetails details)
    {
        Assert.Throws<ArgumentException>(() => ShiftType.Create(Ana, details, 0, Now));
    }

    [Fact]
    public void Create_The21st_IsABusinessRule()
    {
        ShiftType.Create(Ana, Details(), ShiftType.MaxPerUser - 1, Now);

        var error = Assert.Throws<DomainException>(() => ShiftType.Create(Ana, Details(), ShiftType.MaxPerUser, Now));
        Assert.Contains("20", error.Message);
    }

    [Fact]
    public void Change_CanRemoveTheHours()
    {
        var type = ShiftType.Create(Ana, Details(start: new(7, 0), end: new(15, 0)), 0, Now);

        type.Change(Details(name: "Libre", code: "L"));

        Assert.Equal(("Libre", null, null), (type.Name, type.StartTime, type.EndTime));
    }
}

public class ShiftTests
{
    [Fact]
    public void Paint_AndRepaint()
    {
        var (user, morning, night) = (Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid());

        var shift = Shift.Paint(user, new DateOnly(2026, 12, 1), morning);
        shift.Repaint(night);

        Assert.Equal((user, new DateOnly(2026, 12, 1), night), (shift.UserId, shift.Date, shift.ShiftTypeId));
    }

    [Theory]
    [InlineData("1999-12-31")]
    [InlineData("2101-01-01")]
    public void Paint_OutsideTheCalendar_Throws(string date)
    {
        Assert.ThrowsAny<ArgumentException>(() => Shift.Paint(Guid.NewGuid(), DateOnly.Parse(date), Guid.NewGuid()));
    }

    [Fact]
    public void Paint_WithoutAType_Throws()
    {
        Assert.Throws<ArgumentException>(() => Shift.Paint(Guid.NewGuid(), new DateOnly(2026, 12, 1), Guid.Empty));
    }
}

public class GroupShareShiftsTests
{
    [Fact]
    public void Members_DoNotShareByDefault_AndEachChangesTheirOwn()
    {
        var now = new DateTime(2026, 11, 29, 10, 0, 0, DateTimeKind.Utc);
        var (ana, luis) = (Guid.NewGuid(), Guid.NewGuid());
        var group = Group.Create("Casa", "Europe/Madrid", ana, now);
        group.AddMember(luis, now);

        Assert.All(group.Members, m => Assert.False(m.SharesShifts));

        group.ShareShifts(luis, true);

        Assert.True(group.FindMember(luis)!.SharesShifts);
        Assert.False(group.FindMember(ana)!.SharesShifts);
        Assert.Throws<InvalidOperationException>(() => group.ShareShifts(Guid.NewGuid(), true));
    }
}

public class CalendarEventTests
{
    private static readonly DateTime Now = new(2026, 11, 29, 18, 10, 0, DateTimeKind.Utc);
    private static readonly DateOnly Day = new(2026, 12, 3);
    private static readonly Guid GroupId = Guid.NewGuid();
    private static readonly Guid Ana = Guid.NewGuid();
    private static readonly Guid Luis = Guid.NewGuid();

    private static CalendarEventDetails Details(
        string title = "Tutoría de Pablo",
        string? notes = null,
        string? location = null,
        DateOnly? startDate = null,
        TimeOnly? startTime = null,
        DateOnly? endDate = null,
        TimeOnly? endTime = null,
        IReadOnlyList<Guid>? participants = null,
        int? reminder = null) =>
        new(title, notes, location, startDate ?? Day, startTime, endDate ?? startDate ?? Day, endTime,
            participants ?? [], reminder);

    [Fact]
    public void Create_TrimsAndKeepsEverything()
    {
        var calendarEvent = CalendarEvent.Create(
            GroupId,
            Details(title: " Tutoría ", notes: "  ", location: " Colegio ", startTime: new(17, 0), endTime: new(17, 45),
                participants: [Luis], reminder: 60),
            Ana,
            Now,
            "Europe/Madrid");

        Assert.Equal(("Tutoría", null, "Colegio"), (calendarEvent.Title, calendarEvent.Notes, calendarEvent.Location));
        Assert.Equal([Luis], calendarEvent.Participants.Select(p => p.UserId));
        Assert.All(calendarEvent.Participants, p => Assert.Equal((calendarEvent.Id, GroupId), (p.EventId, p.GroupId)));
        Assert.Equal((Ana, Now, Now), (calendarEvent.CreatedById, calendarEvent.CreatedAt, calendarEvent.UpdatedAt));
    }

    [Fact]
    public void Create_AtTheLimits_Works()
    {
        var participants = Enumerable.Range(0, CalendarEvent.MaxParticipants).Select(_ => Guid.NewGuid()).ToList();

        var calendarEvent = CalendarEvent.Create(
            GroupId,
            Details(
                title: new string('a', CalendarEvent.TitleMaxLength),
                notes: new string('a', CalendarEvent.NotesMaxLength),
                location: new string('a', CalendarEvent.LocationMaxLength),
                startDate: new DateOnly(2100, 12, 31),
                endDate: new DateOnly(2100, 12, 31).AddDays(CalendarDates.MaxDaysApart),
                startTime: new(23, 0),
                endTime: new(1, 0),
                participants: participants,
                reminder: CalendarEvent.ReminderMaxMinutes),
            Ana,
            Now,
            "Europe/Madrid");

        Assert.Equal(CalendarEvent.MaxParticipants, calendarEvent.Participants.Count);
    }

    public static TheoryData<CalendarEventDetails> InvalidDetails => new()
    {
        Details(title: ""),
        Details(title: new string('a', CalendarEvent.TitleMaxLength + 1)),
        Details(notes: new string('a', CalendarEvent.NotesMaxLength + 1)),
        Details(location: new string('a', CalendarEvent.LocationMaxLength + 1)),
        Details(startDate: new DateOnly(1999, 12, 31)),
        Details(startDate: new DateOnly(2101, 1, 1)),
        Details(endDate: Day.AddDays(-1)),
        Details(endDate: Day.AddDays(CalendarDates.MaxDaysApart + 1)),
        Details(startTime: new(17, 0)),
        Details(endTime: new(17, 0)),
        Details(startTime: new(17, 0), endTime: new(17, 0)),
        Details(startTime: new(17, 0), endTime: new(16, 59)),
        Details(participants: [Luis, Luis]),
        Details(participants: [Guid.Empty]),
        Details(participants: [.. Enumerable.Range(0, CalendarEvent.MaxParticipants + 1).Select(_ => Guid.NewGuid())]),
        Details(reminder: 10),
        Details(startTime: new(17, 0), endTime: new(18, 0), reminder: -1),
        Details(startTime: new(17, 0), endTime: new(18, 0), reminder: CalendarEvent.ReminderMaxMinutes + 1),
    };

    [Theory]
    [MemberData(nameof(InvalidDetails))]
    public void Create_BreakingARule_Throws(CalendarEventDetails details)
    {
        Assert.Throws<ArgumentException>(() => CalendarEvent.Create(GroupId, details, Ana, Now));
    }

    [Fact]
    public void ATimedEventOverMidnight_EndsAfterItStarts()
    {
        var calendarEvent = CalendarEvent.Create(
            GroupId, Details(startTime: new(23, 0), endDate: Day.AddDays(1), endTime: new(1, 0)), Ana, Now);

        Assert.Equal(Day.AddDays(1), calendarEvent.EndDate);
    }

    [Fact]
    public void Change_ReplacesTheParticipants_AndTouchesUpdatedAt()
    {
        var calendarEvent = CalendarEvent.Create(GroupId, Details(participants: [Ana, Luis]), Ana, Now);
        var later = Now.AddHours(1);

        calendarEvent.Change(calendarEvent.Details with { ParticipantIds = [Luis] }, later);

        Assert.Equal([Luis], calendarEvent.Participants.Select(p => p.UserId));
        Assert.Equal(later, calendarEvent.UpdatedAt);
    }

    [Fact]
    public void RemoveParticipant_OnlyChangesItWhenTheyWereOnIt()
    {
        var calendarEvent = CalendarEvent.Create(GroupId, Details(participants: [Luis]), Ana, Now);

        Assert.False(calendarEvent.RemoveParticipant(Ana, Now.AddHours(1)));
        Assert.Equal(Now, calendarEvent.UpdatedAt);
        Assert.True(calendarEvent.RemoveParticipant(Luis, Now.AddHours(2)));
        Assert.Empty(calendarEvent.Participants);
        Assert.Equal(Now.AddHours(2), calendarEvent.UpdatedAt);
    }

    [Theory]
    [InlineData("2026-11-30", "2026-12-02", true)]  // starts before December, ends in it
    [InlineData("2026-12-31", "2027-01-02", true)]  // starts in December, ends after it
    [InlineData("2026-11-01", "2027-01-31", true)]  // covers December
    [InlineData("2026-11-01", "2026-11-30", false)]
    [InlineData("2027-01-01", "2027-01-01", false)]
    public void Overlaps_December(string start, string end, bool overlaps)
    {
        var calendarEvent = CalendarEvent.Create(
            GroupId, Details(startDate: DateOnly.Parse(start), endDate: DateOnly.Parse(end)), Ana, Now);

        Assert.Equal(overlaps, calendarEvent.Overlaps(new DateOnly(2026, 12, 1), new DateOnly(2026, 12, 31)));
    }
}
