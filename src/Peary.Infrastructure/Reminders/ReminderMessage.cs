using System.Text.Json;
using System.Text.Json.Serialization;
using Peary.Application.Reminders;

namespace Peary.Infrastructure.Reminders;

/// <summary>
/// A reminder as a message of the queue: <c>{"kind":"task","groupId":"…","taskId":"…","at":"…Z"}</c>, or
/// <c>"event"</c> and <c>eventId</c>. Nothing that says who or what it's about (ADR 0005).
/// </summary>
public static class ReminderMessage
{
    private const string TaskKind = "task";
    private const string EventKind = "event";

    public static BinaryData Serialize(Reminder reminder) => BinaryData.FromString(JsonSerializer.Serialize(
        reminder.Kind == ReminderKind.Task
            ? new Body(TaskKind, reminder.GroupId, reminder.ItemId, null, reminder.At)
            : new Body(EventKind, reminder.GroupId, null, reminder.ItemId, reminder.At)));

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

        return body switch
        {
            { GroupId: { } groupId, At: { Kind: DateTimeKind.Utc } at, Kind: TaskKind, TaskId: { } taskId } =>
                new Reminder(ReminderKind.Task, groupId, taskId, at),
            { GroupId: { } groupId, At: { Kind: DateTimeKind.Utc } at, Kind: EventKind, EventId: { } eventId } =>
                new Reminder(ReminderKind.Event, groupId, eventId, at),
            _ => null,
        };
    }

    private sealed record Body(
        [property: JsonPropertyName("kind")] string? Kind,
        [property: JsonPropertyName("groupId")] Guid? GroupId,
        [property: JsonPropertyName("taskId"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] Guid? TaskId,
        [property: JsonPropertyName("eventId"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] Guid? EventId,
        [property: JsonPropertyName("at")] DateTime? At);
}
