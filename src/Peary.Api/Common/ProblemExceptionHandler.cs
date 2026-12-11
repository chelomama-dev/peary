using Microsoft.AspNetCore.Diagnostics;
using Peary.Application.Common;
using Peary.Application.Maps;
using Peary.Domain.Common;

namespace Peary.Api.Common;

/// <summary>
/// Turns the exceptions of the use cases into ProblemDetails (docs/api.md, Errors): a broken business rule is a 409
/// whose <c>detail</c> the app shows as is, in Spanish (so is losing a race with another request twice); validation errors are a 400 with <c>errors</c>; a member
/// trying an admin action is a 403; a deleted account's token is a 401; something the caller can't see is a 404.
/// </summary>
internal sealed class ProblemExceptionHandler(IProblemDetailsService problemDetails) : IExceptionHandler
{
    public async ValueTask<bool> TryHandleAsync(
        HttpContext httpContext, Exception exception, CancellationToken cancellationToken)
    {
        var problem = exception switch
        {
            ValidationException validation => new HttpValidationProblemDetails(
                validation.Errors.ToDictionary(e => e.Key, e => e.Value)) { Status = StatusCodes.Status400BadRequest },
            NotFoundException => new Microsoft.AspNetCore.Mvc.ProblemDetails
            {
                Status = StatusCodes.Status404NotFound, Detail = exception.Message,
            },
            // The token is valid but its account was deleted (ADR 0007): the app signs out on a 401
            AccountDeletedException => new Microsoft.AspNetCore.Mvc.ProblemDetails
            {
                Status = StatusCodes.Status401Unauthorized, Detail = exception.Message,
            },
            ForbiddenException => new Microsoft.AspNetCore.Mvc.ProblemDetails
            {
                Status = StatusCodes.Status403Forbidden, Detail = exception.Message,
            },
            PayloadTooLargeException => new Microsoft.AspNetCore.Mvc.ProblemDetails
            {
                Status = StatusCodes.Status413PayloadTooLarge, Detail = exception.Message,
            },
            // Malformed JSON or a body that doesn't bind. Outside Development the endpoint answers 400 itself; in
            // Development it throws instead (ThrowOnBadRequest), and it must still be a 400, not a 500
            BadHttpRequestException badRequest => new Microsoft.AspNetCore.Mvc.ProblemDetails
            {
                Status = badRequest.StatusCode,
            },
            // Azure Maps isn't configured or didn't answer (ADR 0012): the map has no background, the rest works
            MapsUnavailableException => new Microsoft.AspNetCore.Mvc.ProblemDetails
            {
                Status = StatusCodes.Status503ServiceUnavailable,
                Detail = "El mapa no está disponible ahora mismo.",
            },
            DomainException or ConflictException => new Microsoft.AspNetCore.Mvc.ProblemDetails
            {
                Status = StatusCodes.Status409Conflict, Detail = exception.Message,
            },
            _ => null,
        };

        if (problem is null)
        {
            return false;
        }

        httpContext.Response.StatusCode = problem.Status!.Value;
        return await problemDetails.TryWriteAsync(new ProblemDetailsContext
        {
            HttpContext = httpContext,
            Exception = exception,
            ProblemDetails = problem,
        });
    }
}
