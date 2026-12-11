using Peary.Domain.Groups;
using Peary.Domain.Locations;

namespace Peary.UnitTests.Domain;

public class UserLocationTests
{
    private static readonly DateTime Now = new(2026, 12, 11, 17, 46, 0, DateTimeKind.Utc);
    private static readonly Guid Ana = Guid.NewGuid();

    // Made-up coordinates: no real person's position
    private static UserLocation At(DateTime capturedAt) =>
        UserLocation.Create(Ana, new Position(10.5, 20.25, 15), capturedAt, Now);

    [Fact]
    public void Create_KeepsTheFixAndWhenItArrived()
    {
        var location = UserLocation.Create(Ana, new Position(10.5, -20.25, 15), Now.AddMinutes(-1), Now);

        Assert.Equal(
            (Ana, 10.5, -20.25, 15d, Now.AddMinutes(-1), Now),
            (location.UserId, location.Latitude, location.Longitude, location.Accuracy, location.CapturedAt,
                location.ReceivedAt));
    }

    [Fact]
    public void Update_WithANewerFix_OverwritesIt()
    {
        var location = At(Now.AddMinutes(-10));

        var changed = location.Update(new Position(11, 21, 30), Now.AddMinutes(-1), Now.AddSeconds(5));

        Assert.True(changed);
        Assert.Equal(
            (11d, 21d, 30d, Now.AddMinutes(-1), Now.AddSeconds(5)),
            (location.Latitude, location.Longitude, location.Accuracy, location.CapturedAt, location.ReceivedAt));
    }

    [Fact]
    public void Update_WithAnOlderFix_IsIgnored()
    {
        var location = At(Now.AddMinutes(-1));

        var changed = location.Update(new Position(11, 21, 30), Now.AddMinutes(-10), Now.AddSeconds(5));

        Assert.False(changed);
        Assert.Equal((10.5, Now.AddMinutes(-1), Now), (location.Latitude, location.CapturedAt, location.ReceivedAt));
    }

    [Theory]
    [InlineData(-90.01, 0, 0)]
    [InlineData(90.01, 0, 0)]
    [InlineData(0, -180.01, 0)]
    [InlineData(0, 180.01, 0)]
    [InlineData(0, 0, -0.1)]
    [InlineData(0, 0, 100_000.1)]
    [InlineData(double.NaN, 0, 0)]
    [InlineData(0, double.PositiveInfinity, 0)]
    public void Position_OutOfRange_Throws(double latitude, double longitude, double accuracy)
    {
        Assert.Throws<ArgumentOutOfRangeException>(() => new Position(latitude, longitude, accuracy));
    }

    [Theory]
    [InlineData(-90, -180, 0)]
    [InlineData(90, 180, 100_000)]
    public void Position_AtTheLimits_IsValid(double latitude, double longitude, double accuracy)
    {
        _ = new Position(latitude, longitude, accuracy);
    }

    [Fact]
    public void Create_WithACaptureTooFarInTheFuture_Throws()
    {
        Assert.Throws<ArgumentOutOfRangeException>(() => At(Now + UserLocation.MaxClockSkew + TimeSpan.FromSeconds(1)));
        _ = At(Now + UserLocation.MaxClockSkew);
    }

    [Fact]
    public void Group_ShareLocation_IsOffByDefault_AndOnlyChangesThatMember()
    {
        var group = Group.Create("Casa", "Europe/Madrid", Ana, Now);
        var luis = Guid.NewGuid();
        group.AddMember(luis, Now);

        Assert.All(group.Members, m => Assert.False(m.SharesLocation));
        group.ShareLocation(luis, true);

        Assert.True(group.FindMember(luis)!.SharesLocation);
        Assert.False(group.FindMember(Ana)!.SharesLocation);
        Assert.False(group.FindMember(luis)!.SharesShifts);
    }
}
