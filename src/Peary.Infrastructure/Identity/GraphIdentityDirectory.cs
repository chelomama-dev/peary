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
            var deleted = await DeleteAsync("users", $"users/{userId:D}", cancellationToken);
            if (deleted == Answer.Failed)
            {
                return IdentityDeletionResult.Failed;
            }

            // Graph is eventually consistent: right after deleting, the user may not be in deleted items yet, and a 404
            // then would leave it restorable for 30 days. Only a 404 after an earlier run's delete (404 on the first
            // call too) means it's gone; otherwise the next run tries again
            return await DeleteAsync("deleted items", $"directory/deletedItems/{userId:D}", cancellationToken) switch
            {
                Answer.Deleted => IdentityDeletionResult.Deleted,
                Answer.NotFound when deleted == Answer.NotFound => IdentityDeletionResult.Deleted,
                _ => IdentityDeletionResult.Failed,
            };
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

    private enum Answer { Deleted, NotFound, Failed }

    private async Task<Answer> DeleteAsync(string what, string path, CancellationToken cancellationToken)
    {
        var token = await credential.GetTokenAsync(GraphScope, cancellationToken);
        using var request = new HttpRequestMessage(HttpMethod.Delete, path);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token.Token);
        using var response = await http.SendAsync(request, cancellationToken);
        if (response.IsSuccessStatusCode)
        {
            return Answer.Deleted;
        }

        if (response.StatusCode == HttpStatusCode.NotFound)
        {
            return Answer.NotFound;
        }

        logger.LogWarning(
            "Microsoft Graph answered {StatusCode} to deleting a user from {What}.", (int)response.StatusCode, what);
        return Answer.Failed;
    }
}
