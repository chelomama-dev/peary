using Peary.Domain.Devices;
using Peary.Domain.Users;

namespace Peary.UnitTests.Domain;

public class UserAndDeviceTests
{
    private static readonly DateTime Now = new(2026, 11, 25, 18, 0, 0, DateTimeKind.Utc);

    [Fact]
    public void User_UpdateProfile_NormalizesAndReportsChanges()
    {
        var user = User.Create(Guid.NewGuid(), " Ana ", "Ana@Example.com", Now);

        Assert.Equal(("Ana", "ana@example.com"), (user.Name, user.Email));
        Assert.False(user.UpdateProfile("Ana", "ANA@example.com"));
        Assert.True(user.UpdateProfile("", null));
        Assert.Equal((null, null), (user.Name, user.Email));
    }

    [Fact]
    public void Device_Update_MovesTheInstallationToTheNewUser()
    {
        var device = Device.Register(Guid.NewGuid(), Guid.NewGuid(), DevicePlatform.Android, "token-1", Now);
        var other = Guid.NewGuid();

        device.Update(other, DevicePlatform.Android, "token-2", Now.AddHours(1));

        Assert.Equal((other, "token-2", Now.AddHours(1)), (device.UserId, device.PushToken, device.UpdatedAt));
    }

    [Fact]
    public void Device_WithoutToken_Throws()
    {
        Assert.Throws<ArgumentException>(
            () => Device.Register(Guid.NewGuid(), Guid.NewGuid(), DevicePlatform.Android, " ", Now));
    }
}
