using System.Net;
using System.Net.Http.Headers;
using Azure.Core;
using Azure.Identity;
using Microsoft.Extensions.Logging;
using Peary.Application.Abstractions;

namespace Peary.Infrastructure.Identity;

/// <summary>
/// Deletes Entra users through Microsoft Graph v1.0 with the app's own token (client credentials). Two plain
/// requests, so no Graph SDK: <c>DELETE /users/{id}</c> (<c>User.ReadWrite.All</c>), then
/// <c>DELETE /directory/deletedItems/{id}</c> (<c>User.DeleteRestore.All</c>), checked on 2026-12-02.
/// </summary>
public sealed class GraphIdentityDirectory(
    HttpClient http, TokenCredential credential, ILogger<GraphIdentityDirectory> logger) : IIdentityDirectory
{
    public static readonly Uri BaseAddress = new("https://graph.microsoft.com/v1.0/");

    private static readonly TokenRequestContext GraphScope = new(["https://graph.microsoft.com/.default"]);

    public async Task<IdentityDeletionResult> DeleteUserAsync(Guid userId, CancellationToken cancellationToken)
    {
        try
        {
            // A 404 on the first: deleted before (a run that failed on the second step), so it may still be restorable
            return await DeleteAsync("users", $"users/{userId:D}", cancellationToken)
                && await DeleteAsync("deleted items", $"directory/deletedItems/{userId:D}", cancellationToken)
                    ? IdentityDeletionResult.Deleted
                    : IdentityDeletionResult.Failed;
        }
        catch (Exception exception) when (
            exception is HttpRequestException or AuthenticationFailedException
            || (exception is OperationCanceledException && !cancellationToken.IsCancellationRequested))
        {
            // Only the type: a message could carry a token or the tenant's details
            logger.LogWarning("Calling Microsoft Graph failed: {ErrorType}.", exception.GetType().Name);
            return IdentityDeletionResult.Failed;
        }
    }

    /// <summary>Whether it's gone: deleted now, or not there.</summary>
    private async Task<bool> DeleteAsync(string what, string path, CancellationToken cancellationToken)
    {
        var token = await credential.GetTokenAsync(GraphScope, cancellationToken);
        using var request = new HttpRequestMessage(HttpMethod.Delete, path);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token.Token);
        using var response = await http.SendAsync(request, cancellationToken);
        if (response.IsSuccessStatusCode || response.StatusCode == HttpStatusCode.NotFound)
        {
            return true;
        }

        logger.LogWarning(
            "Microsoft Graph answered {StatusCode} to deleting a user from {What}.", (int)response.StatusCode, what);
        return false;
    }
}
