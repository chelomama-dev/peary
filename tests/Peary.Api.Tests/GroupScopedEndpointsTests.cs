using System.Net;
using System.Text;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Routing;
using Microsoft.Extensions.DependencyInjection;
using Peary.Api.Tests.Infrastructure;

namespace Peary.Api.Tests;

/// <summary>
/// ADR 0002 as a safety net: every endpoint under <c>/api/groups/{groupId}</c>, including ones added later (tasks),
/// answers 404 to someone who isn't a member, before it reads or changes anything.
/// </summary>
[Collection(ApiCollection.Name)]
public class GroupScopedEndpointsTests(PearyApiFactory factory)
{
    [Fact]
    public async Task EveryGroupScopedEndpoint_HidesTheGroupFromNonMembers()
    {
        var owner = factory.CreateUser();
        var group = await owner.CreateGroupAsync();
        var outsider = factory.CreateUser();

        var endpoints = factory.Services.GetRequiredService<EndpointDataSource>().Endpoints
            .OfType<RouteEndpoint>()
            .Where(e => e.RoutePattern.GetParameter("groupId") is not null)
            .ToList();
        Assert.NotEmpty(endpoints);

        foreach (var endpoint in endpoints)
        {
            foreach (var method in endpoint.Metadata.GetMetadata<HttpMethodMetadata>()!.HttpMethods)
            {
                var path = PathOf(endpoint, group.GroupId);
                var request = new HttpRequestMessage(new HttpMethod(method), path)
                {
                    Content = new StringContent("{}", Encoding.UTF8, "application/json"),
                };

                var response = await outsider.Client.SendAsync(request);

                Assert.True(
                    response.StatusCode == HttpStatusCode.NotFound,
                    $"{method} {path} answered {(int)response.StatusCode} to a non-member.");
            }
        }
    }

    // Real group ID, made-up IDs for everything else
    private static string PathOf(RouteEndpoint endpoint, Guid groupId) =>
        "/" + string.Join('/', endpoint.RoutePattern.PathSegments.Select(segment => string.Concat(
            segment.Parts.Select(part => part switch
            {
                Microsoft.AspNetCore.Routing.Patterns.RoutePatternLiteralPart literal => literal.Content,
                Microsoft.AspNetCore.Routing.Patterns.RoutePatternParameterPart { Name: "groupId" } => groupId.ToString(),
                Microsoft.AspNetCore.Routing.Patterns.RoutePatternParameterPart => Guid.NewGuid().ToString(),
                _ => throw new InvalidOperationException($"Unexpected route part in {endpoint.RoutePattern.RawText}."),
            }))));
}
