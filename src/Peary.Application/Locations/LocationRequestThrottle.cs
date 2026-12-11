using System.Collections.Concurrent;

namespace Peary.Application.Locations;

/// <summary>
/// At most one <c>locationRequest</c> per member every <see cref="Interval"/>, whoever asks: Android deprioritises
/// silent high-priority messages that are overused (ADR 0011).
/// </summary>
/// <remarks>
/// In memory, one per process: the API runs as a single replica (ADR 0008). A restart forgets it, which at worst
/// sends one extra request per member. With more replicas each would allow its own, and it would have to move to the
/// database.
/// </remarks>
public sealed class LocationRequestThrottle
{
    public static readonly TimeSpan Interval = TimeSpan.FromMinutes(5);

    private readonly ConcurrentDictionary<Guid, DateTime> _lastAsked = new();

    /// <summary>Whether this member may be asked now; if so, it counts as asked from now on.</summary>
    public bool TryAcquire(Guid userId, DateTime now)
    {
        Prune(now);
        while (true)
        {
            if (!_lastAsked.TryGetValue(userId, out var last))
            {
                if (_lastAsked.TryAdd(userId, now))
                {
                    return true;
                }

                continue;
            }

            if (now - last < Interval)
            {
                return false;
            }

            // Only if nobody else took it in between
            if (_lastAsked.TryUpdate(userId, now, last))
            {
                return true;
            }
        }
    }

    // Members asked long ago don't need remembering: the dictionary stays the size of the last few minutes
    private void Prune(DateTime now)
    {
        foreach (var (userId, last) in _lastAsked)
        {
            if (now - last >= Interval)
            {
                _lastAsked.TryRemove(new KeyValuePair<Guid, DateTime>(userId, last));
            }
        }
    }
}
