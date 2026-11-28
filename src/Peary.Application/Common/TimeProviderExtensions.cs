namespace Peary.Application.Common;

internal static class TimeProviderExtensions
{
    /// <summary>Now, as a UTC <see cref="DateTime"/> (every timestamp is UTC).</summary>
    public static DateTime UtcNow(this TimeProvider time) => time.GetUtcNow().UtcDateTime;
}
