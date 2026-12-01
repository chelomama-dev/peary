using System.Threading.Channels;

namespace Peary.Application.Reminders;

/// <summary>
/// Tells the one who runs <see cref="RepairRemindersHandler"/> that a reminder couldn't be scheduled. Only in this
/// process: if the replica stops first, the next one repairs when it starts.
/// </summary>
public sealed class RepairSignal
{
    // Many requests are one
    private readonly Channel<bool> _requests = Channel.CreateBounded<bool>(
        new BoundedChannelOptions(1) { FullMode = BoundedChannelFullMode.DropWrite });

    public void Request() => _requests.Writer.TryWrite(true);

    /// <summary>The repair is about to run: it answers what was requested so far.</summary>
    public void Clear() => _requests.Reader.TryRead(out _);

    public Task WaitAsync(CancellationToken cancellationToken) =>
        _requests.Reader.WaitToReadAsync(cancellationToken).AsTask();
}
