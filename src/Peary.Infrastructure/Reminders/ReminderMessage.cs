using System.Text.Json;
using System.Text.Json.Serialization;
using Peary.Application.Reminders;

namespace Peary.Infrastructure.Reminders;

/// <summary>
/// A reminder as a message of the queue: <c>{"kind":"errand","groupId":"…","errandId":"…","at":"…Z"}</c>. Nothing that
/// says who or what it's about (ADR 0005).
/// </summary>
/// <remarks>
/// Messages of the tasks and events that errands replaced (ADR 0010) don't parse: nothing was deployed with them.
/// </remarks>
public static class ReminderMessage
{
    private const string ErrandKind = "errand";

    public static BinaryData Serialize(Reminder reminder) => BinaryData.FromString(JsonSerializer.Serialize(
        new Body(ErrandKind, reminder.GroupId, reminder.ErrandId, reminder.At)));

    /// <summary>The reminder, or null if the message isn't one.</summary>
    public static Reminder? TryParse(BinaryData message)
    {
        Body? body;
        try
        {
            body = JsonSerializer.Deserialize<Body>(message);
        }
        catch (JsonException)
        {
            return null;
        }

        return body is { Kind: ErrandKind, GroupId: { } groupId, ErrandId: { } errandId, At: { Kind: DateTimeKind.Utc } at }
            ? new Reminder(groupId, errandId, at)
            : null;
    }

    private sealed record Body(
        [property: JsonPropertyName("kind")] string? Kind,
        [property: JsonPropertyName("groupId")] Guid? GroupId,
        [property: JsonPropertyName("errandId")] Guid? ErrandId,
        [property: JsonPropertyName("at")] DateTime? At);
}
