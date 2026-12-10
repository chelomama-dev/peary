using System.Globalization;
using Peary.Application.Common;
using Peary.Domain.Groups;

namespace Peary.Application.Reminders;

/// <summary>What a reminder says (docs/api.md, "Push notifications").</summary>
public static class ReminderText
{
    /// <summary>
    /// "Dentista de Pablo, hoy a las 17:30", or "Cumpleaños de la abuela, mañana" for a whole-day errand (no time).
    /// </summary>
    /// <param name="date">The errand's date, in the group's time zone.</param>
    /// <param name="time">Its start time; null for the whole day.</param>
    /// <param name="utcNow">When it is sent: what "hoy" means.</param>
    public static string Body(string title, DateOnly date, TimeOnly? time, string timeZone, DateTime utcNow)
    {
        var today = GroupTimeZone.Today(timeZone, utcNow);
        var day = (date.DayNumber - today.DayNumber) switch
        {
            0 => "hoy",
            1 => "mañana",
            _ => $"el {date.ToString("dd'/'MM", CultureInfo.InvariantCulture)}",
        };
        return time is { } at ? $"{title}, {day} a las {ContractFormat.Format(at)}" : $"{title}, {day}";
    }
}
