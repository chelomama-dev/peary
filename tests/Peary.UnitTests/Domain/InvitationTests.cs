using Peary.Domain.Invitations;
using Peary.Domain.Users;

namespace Peary.UnitTests.Domain;

public class InvitationTests
{
    private static readonly DateTime Now = new(2026, 11, 25, 18, 0, 0, DateTimeKind.Utc);

    [Fact]
    public void Create_NormalizesTheAddressAndExpiresInSevenDays()
    {
        var invitation = Invitation.Create(Guid.NewGuid(), "  Lucia@Example.COM ", Guid.NewGuid(), Now);

        Assert.Equal("lucia@example.com", invitation.Email);
        Assert.Equal(Now.AddDays(7), invitation.ExpiresAt);
        Assert.True(invitation.IsFor("LUCIA@example.com"));
        Assert.False(invitation.IsFor("other@example.com"));
        Assert.False(invitation.IsFor(null));
    }

    [Fact]
    public void IsExpired_FromTheExpiryOn()
    {
        var invitation = Invitation.Create(Guid.NewGuid(), "lucia@example.com", Guid.NewGuid(), Now);

        Assert.False(invitation.IsExpired(Now.AddDays(7).AddTicks(-1)));
        Assert.True(invitation.IsExpired(Now.AddDays(7)));
    }

    [Fact]
    public void Renew_WhileOpen_ExtendsItAndKeepsCreatedAt()
    {
        var invitation = Invitation.Create(Guid.NewGuid(), "lucia@example.com", Guid.NewGuid(), Now);
        var admin = Guid.NewGuid();

        invitation.Renew(admin, Now.AddDays(3));

        Assert.Equal(Now, invitation.CreatedAt);
        Assert.Equal(Now.AddDays(10), invitation.ExpiresAt);
        Assert.Equal(admin, invitation.InvitedById);
    }

    [Fact]
    public void Renew_AfterExpiry_StartsOver()
    {
        var invitation = Invitation.Create(Guid.NewGuid(), "lucia@example.com", Guid.NewGuid(), Now);

        invitation.Renew(Guid.NewGuid(), Now.AddDays(30));

        Assert.Equal(Now.AddDays(30), invitation.CreatedAt);
        Assert.Equal(Now.AddDays(37), invitation.ExpiresAt);
    }

    [Theory]
    [InlineData("lucia@example.com", true)]
    [InlineData(" Lucia@Example.com ", true)]
    [InlineData("lucia@localhost", false)]
    [InlineData("not-an-email", false)]
    [InlineData("Lucía <lucia@example.com>", false)]
    [InlineData("", false)]
    [InlineData(null, false)]
    public void EmailAddress_IsValid(string? email, bool valid)
    {
        Assert.Equal(valid, EmailAddress.IsValid(email));
    }
}
