using System.Net;
using Azure.Core;
using Microsoft.Extensions.Logging.Abstractions;
using Peary.Application.Abstractions;
using Peary.Infrastructure.Identity;

namespace Peary.Api.Tests;

/// <summary>
/// Deleting an Entra user through Microsoft Graph (ADR 0007), against a fake Graph: nothing leaves the process. Needs
/// no database.
/// </summary>
public sealed class GraphIdentityDirectoryTests
{
    private static readonly Guid UserId = Guid.Parse("6b1d2c8e-5f0a-4c1e-9a7b-2d3e4f5a6b7c");

    private readonly FakeGraph _graph = new();

    [Fact]
    public async Task DeleteUser_CallsUsersThenDeletedItems_WithBearer()
    {
        var result = await NewDirectory().DeleteUserAsync(UserId, default);

        Assert.Equal(IdentityDeletionResult.Deleted, result);
        Assert.Equal(
        [
            (HttpMethod.Delete, $"https://graph.microsoft.com/v1.0/users/{UserId}", "Bearer graph-token"),
            (HttpMethod.Delete, $"https://graph.microsoft.com/v1.0/directory/deletedItems/{UserId}", "Bearer graph-token"),
        ],
        _graph.Requests);
    }

    [Fact]
    public async Task DeleteUser_404OnUsers_StillPurgesDeletedItems_ReturnsDeleted()
    {
        _graph.Answers.Enqueue(HttpStatusCode.NotFound);

        var result = await NewDirectory().DeleteUserAsync(UserId, default);

        Assert.Equal(IdentityDeletionResult.Deleted, result);
        Assert.Equal(2, _graph.Requests.Count);
    }

    [Fact]
    public async Task DeleteUser_404OnDeletedItemsRightAfterDeleting_ReturnsFailed()
    {
        // Graph is eventually consistent: the user may not be in deleted items yet. Done would leave it restorable
        _graph.Answers.Enqueue(HttpStatusCode.NoContent);
        _graph.Answers.Enqueue(HttpStatusCode.NotFound);

        Assert.Equal(IdentityDeletionResult.Failed, await NewDirectory().DeleteUserAsync(UserId, default));
    }

    [Fact]
    public async Task DeleteUser_404OnBoth_ReturnsDeleted()
    {
        _graph.Answers.Enqueue(HttpStatusCode.NotFound);
        _graph.Answers.Enqueue(HttpStatusCode.NotFound);

        Assert.Equal(IdentityDeletionResult.Deleted, await NewDirectory().DeleteUserAsync(UserId, default));
    }

    [Theory]
    [InlineData(HttpStatusCode.InternalServerError, 1)]
    [InlineData(HttpStatusCode.TooManyRequests, 1)]
    [InlineData(HttpStatusCode.Forbidden, 1)]
    public async Task DeleteUser_FailureOnUsers_ReturnsFailed_WithoutPurging(HttpStatusCode status, int requests)
    {
        _graph.Answers.Enqueue(status);

        Assert.Equal(IdentityDeletionResult.Failed, await NewDirectory().DeleteUserAsync(UserId, default));
        Assert.Equal(requests, _graph.Requests.Count);
    }

    [Theory]
    [InlineData(HttpStatusCode.InternalServerError)]
    [InlineData(HttpStatusCode.TooManyRequests)]
    public async Task DeleteUser_500Or429OnDeletedItems_ReturnsFailed(HttpStatusCode status)
    {
        _graph.Answers.Enqueue(HttpStatusCode.NoContent);
        _graph.Answers.Enqueue(status);

        Assert.Equal(IdentityDeletionResult.Failed, await NewDirectory().DeleteUserAsync(UserId, default));
    }

    [Fact]
    public async Task DeleteUser_NetworkOrTokenFailure_ReturnsFailed()
    {
        _graph.Throw = new HttpRequestException("No route to host.");
        Assert.Equal(IdentityDeletionResult.Failed, await NewDirectory().DeleteUserAsync(UserId, default));

        var withoutToken = new GraphIdentityDirectory(
            NewClient(), new FakeCredential(fail: true), NullLogger<GraphIdentityDirectory>.Instance);
        Assert.Equal(IdentityDeletionResult.Failed, await withoutToken.DeleteUserAsync(UserId, default));
    }

    private GraphIdentityDirectory NewDirectory() =>
        new(NewClient(), new FakeCredential(fail: false), NullLogger<GraphIdentityDirectory>.Instance);

    private HttpClient NewClient() => new(_graph) { BaseAddress = GraphIdentityDirectory.BaseAddress };

    private sealed class FakeGraph : HttpMessageHandler
    {
        public Queue<HttpStatusCode> Answers { get; } = [];

        public List<(HttpMethod, string, string)> Requests { get; } = [];

        public Exception? Throw { get; set; }

        protected override Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request, CancellationToken cancellationToken)
        {
            if (Throw is not null)
            {
                throw Throw;
            }

            Requests.Add((request.Method, request.RequestUri!.ToString(), request.Headers.Authorization!.ToString()));
            var status = Answers.TryDequeue(out var answer) ? answer : HttpStatusCode.NoContent;
            return Task.FromResult(new HttpResponseMessage(status));
        }
    }

    private sealed class FakeCredential(bool fail) : TokenCredential
    {
        public override AccessToken GetToken(TokenRequestContext requestContext, CancellationToken cancellationToken) =>
            throw new NotSupportedException();

        public override ValueTask<AccessToken> GetTokenAsync(
            TokenRequestContext requestContext, CancellationToken cancellationToken)
        {
            Assert.Equal(["https://graph.microsoft.com/.default"], requestContext.Scopes);
            return fail
                ? throw new Azure.Identity.AuthenticationFailedException("Wrong secret.")
                : ValueTask.FromResult(new AccessToken("graph-token", DateTimeOffset.UtcNow.AddHours(1)));
        }
    }
}
