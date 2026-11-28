using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace Peary.Api.Tests.Infrastructure;

public static class ProblemAssertions
{
    /// <summary>A ProblemDetails with this status; returns its JSON for further checks.</summary>
    public static async Task<JsonElement> AssertProblemAsync(this HttpResponseMessage response, HttpStatusCode status)
    {
        Assert.Equal(status, response.StatusCode);
        Assert.Equal("application/problem+json", response.Content.Headers.ContentType?.MediaType);
        var problem = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal((int)status, problem.GetProperty("status").GetInt32());
        return problem;
    }

    /// <summary>A 409 whose detail is meant for the user (in Spanish).</summary>
    public static async Task<string> AssertConflictAsync(this HttpResponseMessage response)
    {
        var problem = await response.AssertProblemAsync(HttpStatusCode.Conflict);
        var detail = problem.GetProperty("detail").GetString();
        Assert.False(string.IsNullOrWhiteSpace(detail));
        return detail!;
    }

    /// <summary>A 400 with an <c>errors</c> entry for each of these fields.</summary>
    public static async Task AssertValidationErrorAsync(this HttpResponseMessage response, params string[] fields)
    {
        var problem = await response.AssertProblemAsync(HttpStatusCode.BadRequest);
        var errors = problem.GetProperty("errors");
        foreach (var field in fields)
        {
            Assert.True(errors.TryGetProperty(field, out _), $"Expected a validation error for '{field}': {errors}");
        }
    }

}
