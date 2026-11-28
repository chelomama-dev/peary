using Peary.Application.Common;

namespace Peary.Api.Endpoints;

/// <summary>
/// Wraps every API endpoint in <see cref="ConflictRetry"/>. It runs before the group membership filters, so a retry
/// checks the membership again.
/// </summary>
internal sealed class ConflictRetryFilter : IEndpointFilter
{
    public ValueTask<object?> InvokeAsync(EndpointFilterInvocationContext context, EndpointFilterDelegate next) =>
        new(context.HttpContext.RequestServices.GetRequiredService<ConflictRetry>()
            .RunAsync(() => next(context).AsTask()));
}
