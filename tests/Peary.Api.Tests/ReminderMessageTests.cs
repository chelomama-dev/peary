using System.Text.Json;
using Peary.Application.Reminders;
using Peary.Infrastructure.Reminders;

namespace Peary.Api.Tests;

public class ReminderMessageTests
{
    private static readonly Guid Group = Guid.Parse("6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c");
    private static readonly Guid Item = Guid.Parse("0f3c2b1a-9e8d-4c7b-a6f5-e4d3c2b1a098");

    // Only ids, the kind and the instant (ADR 0005)
    [Fact]
    public void AReminder_IsItsIdsAndItsInstant_AndComesBackTheSame()
    {
        var reminder = new Reminder(Group, Item, new DateTime(2026, 11, 27, 15, 30, 0, DateTimeKind.Utc));

        var body = ReminderMessage.Serialize(reminder);

        Assert.Equal(
            $$"""{"kind":"errand","groupId":"{{Group}}","errandId":"{{Item}}","at":"2026-11-27T15:30:00Z"}""",
            body.ToString());
        Assert.Equal(reminder, ReminderMessage.TryParse(body));
        Assert.Equal(DateTimeKind.Utc, ReminderMessage.TryParse(body)!.At.Kind);
    }

    [Theory]
    [InlineData("")]
    [InlineData("not json")]
    [InlineData("null")]
    [InlineData("[]")]
    [InlineData("{}")]
    [InlineData("""{"kind":"errand","groupId":"6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c","at":"2026-11-27T15:30:00Z"}""")]
    // The kinds before errands (ADR 0010)
    [InlineData("""{"kind":"task","groupId":"6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c","taskId":"0f3c2b1a-9e8d-4c7b-a6f5-e4d3c2b1a098","at":"2026-11-27T15:30:00Z"}""")]
    [InlineData("""{"kind":"event","groupId":"6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c","eventId":"0f3c2b1a-9e8d-4c7b-a6f5-e4d3c2b1a098","at":"2026-11-27T15:30:00Z"}""")]
    [InlineData("""{"kind":"task","groupId":"6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c","errandId":"0f3c2b1a-9e8d-4c7b-a6f5-e4d3c2b1a098","at":"2026-11-27T15:30:00Z"}""")]
    [InlineData("""{"kind":"event","groupId":"6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c","errandId":"0f3c2b1a-9e8d-4c7b-a6f5-e4d3c2b1a098","at":"2026-11-27T15:30:00Z"}""")]
    [InlineData("""{"kind":"shift","groupId":"6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c","errandId":"0f3c2b1a-9e8d-4c7b-a6f5-e4d3c2b1a098","at":"2026-11-27T15:30:00Z"}""")]
    [InlineData("""{"kind":"errand","groupId":"nope","errandId":"0f3c2b1a-9e8d-4c7b-a6f5-e4d3c2b1a098","at":"2026-11-27T15:30:00Z"}""")]
    [InlineData("""{"kind":"errand","groupId":"6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c","errandId":"0f3c2b1a-9e8d-4c7b-a6f5-e4d3c2b1a098"}""")]
    [InlineData("""{"kind":"errand","groupId":"6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c","errandId":"0f3c2b1a-9e8d-4c7b-a6f5-e4d3c2b1a098","at":"2026-11-27T15:30:00"}""")]
    [InlineData("""{"kind":"errand","groupId":"6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c","errandId":"0f3c2b1a-9e8d-4c7b-a6f5-e4d3c2b1a098","at":1}""")]
    public void AnythingElse_IsNotOne(string body) => Assert.Null(ReminderMessage.TryParse(BinaryData.FromString(body)));

    [Fact]
    public void NotEvenBytesThatAreNotText() =>
        Assert.Null(ReminderMessage.TryParse(BinaryData.FromBytes(new byte[] { 0xff, 0xfe, 0x00 })));
}
