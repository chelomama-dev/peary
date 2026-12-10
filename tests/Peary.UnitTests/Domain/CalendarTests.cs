using Peary.Domain.Calendar;
using Peary.Domain.Common;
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
