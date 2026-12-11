using System.Globalization;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.RateLimiting;

namespace Peary.Api.Common;

/// <summary>
/// The "Maps:RateLimit" configuration section: a token bucket per user for the map endpoints (ADR 0012). The defaults
/// let someone pan and zoom freely (a screen is a few dozen tiles) and stop a runaway client long before the free tier.
/// </summary>
internal sealed class MapsRateLimitOptions
{
    public const string SectionName = "Maps:RateLimit";

    /// <summary>Requests a user can make at once.</summary>
    public int Burst { get; init; } = 600;

    /// <summary>Requests a user gets back every minute.</summary>
    public int PerMinute { get; init; } = 300;
}

internal static class MapsRateLimit
{
    public const string PolicyName = "maps";

    private static readonly TimeSpan Period = TimeSpan.FromSeconds(10);

    /// <summary>
    /// Per user (the token's <c>oid</c>), in memory: the API runs as a single replica (ADR 0008). Over the limit the
    /// answer is a 429 with <c>Retry-After</c>.
    /// </summary>
    public static WebApplicationBuilder AddMapsRateLimit(this WebApplicationBuilder builder)
    {
        var settings = builder.Configuration.GetSection(MapsRateLimitOptions.SectionName).Get<MapsRateLimitOptions>()
            ?? new MapsRateLimitOptions();
        var perPeriod = Math.Max(1, (int)Math.Round(settings.PerMinute * Period / TimeSpan.FromMinutes(1)));

        builder.Services.AddRateLimiter(options =>
        {
            options.AddPolicy(PolicyName, http => RateLimitPartition.GetTokenBucketLimiter(
                // Behind the authorization policy, which requires oid
                http.User.FindFirst("oid")?.Value ?? string.Empty,
                _ => new TokenBucketRateLimiterOptions
                {
                    TokenLimit = settings.Burst,
                    TokensPerPeriod = perPeriod,
                    ReplenishmentPeriod = Period,
                    QueueLimit = 0,
                    AutoReplenishment = true,
                }));

            options.OnRejected = async (context, cancellationToken) =>
            {
                var http = context.HttpContext;
                var retryAfter = context.Lease.TryGetMetadata(MetadataName.RetryAfter, out var wait) ? wait : Period;
                http.Response.StatusCode = StatusCodes.Status429TooManyRequests;
                http.Response.Headers.RetryAfter =
                    Math.Max(1, (int)Math.Ceiling(retryAfter.TotalSeconds)).ToString(CultureInfo.InvariantCulture);
                await http.RequestServices.GetRequiredService<IProblemDetailsService>().TryWriteAsync(
                    new ProblemDetailsContext
                    {
                        HttpContext = http,
                        ProblemDetails = new Microsoft.AspNetCore.Mvc.ProblemDetails
                        {
                            Status = StatusCodes.Status429TooManyRequests,
                            Detail = "Demasiadas peticiones del mapa. Espera un momento.",
                        },
                    });
            };
        });

        return builder;
    }
}
